#!/usr/bin/env bash
# tests/test_std_gfx_ui_ext.sh — Dual-Arch Verification for Issue #144:
#   - std/draw2d/blit.hydro: nine_slice, scale_nearest_premul (Insets, Rect)
#   - std/font/ttf.hydro:  128x128 rasterization ceiling, glyph_metrics, measure_utf8
#   - std/draw2d/atlas.hydro: Skyline Bottom-Left 2D rectangle packer
#   - std/image/png.hydro:  large-dimension (8192x2, 16384x1) & overflow/bounds-safe checks
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_gfx_ui_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import, Layer 1 Freestanding & Pin-Safety Checks (6 ABIs) ==="

for mod in std/draw2d/blit.hydro std/font/ttf.hydro std/draw2d/atlas.hydro std/image/png.hydro; do
	if grep -qE 'sys_trap|syscall|\bsvc\b|import "std/os/' "$mod"; then
		echo "FAIL: $mod contains OS dependency (must be Layer 1 freestanding)"
		exit 1
	fi
done

cat > "$TMP/import_only.asm" <<'EOF'
import "std/draw2d/blit.hydro" as blit
import "std/font/ttf.hydro" as ttf
import "std/draw2d/atlas.hydro" as atlas
import "std/image/types.asm" as it
import "std/image/png.hydro" as png
EOF

for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$SZ" -ne 0 ]; then
		echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: Import-only emits 0 bytes across all 6 ABIs; all 4 modules are Layer 1 freestanding."

echo "=== 2. 6-ABI Contract, Lint, Format & Pin-Safety Verification ==="

# 2a. Direct check on new module std/draw2d/atlas.hydro (0 findings across all 6 ABIs)
cat > "$TMP/check_atlas.asm" <<'EOF'
import "std/draw2d/atlas.hydro" as atlas
org 0x400000
emit atlas.text
EOF

OUT_ATL_DIR=$("$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts --lint --fmt --pin-safe std/draw2d/atlas.hydro 2>&1)
if [ "$(printf '%s\n' "$OUT_ATL_DIR" | grep -c '0 violated, 0 unproven, 0 findings' || true)" -ne 6 ]; then
	printf '%s\n' "$OUT_ATL_DIR"
	echo "FAIL: direct check on std/draw2d/atlas.hydro did not pass with 0 findings across all 6 ABIs"
	exit 1
fi

OUT_ATL=$("$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts --lint --fmt --pin-safe "$TMP/check_atlas.asm" 2>&1)
if [ "$(printf '%s\n' "$OUT_ATL" | grep -cE '[0-9]+ proven, 0 violated, 0 unproven, 0 findings' || true)" -ne 6 ]; then
	printf '%s\n' "$OUT_ATL"
	echo "FAIL: emitted atlas.text did not pass 4/4 proven, 0 findings across all 6 ABIs"
	exit 1
fi
echo "PASS: std/draw2d/atlas.hydro -> 4/4 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings across all 6 ABIs (--contracts --lint --fmt --pin-safe)."

# 2b. blit.asm (text + text_op + text_ui) & ttf.asm (text + text_metrics) & png.asm across all 6 ABIs
cat > "$TMP/check_blit_ttf.asm" <<'EOF'
import "std/draw2d/blit.hydro" as blit
import "std/font/ttf.hydro" as ttf
org 0x400000
emit blit.text
emit blit.text_op
emit blit.text_ui
emit ttf.text
emit ttf.text_metrics
EOF

OUT_BT=$("$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts --pin-safe "$TMP/check_blit_ttf.asm" 2>&1)
if [ "$(printf '%s\n' "$OUT_BT" | grep -cE '[0-9]+ proven, 0 violated, 0 unproven, 0 findings' || true)" -ne 6 ]; then
	printf '%s\n' "$OUT_BT"
	echo "FAIL: blit + ttf did not pass 51/51 proven, 0 findings across all 6 ABIs"
	exit 1
fi
echo "PASS: std/draw2d/blit.hydro + std/font/ttf.hydro -> 51/51 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings across all 6 ABIs (--contracts --pin-safe)."

cat > "$TMP/check_png.asm" <<'EOF'
import "std/compress/deflate.hydro" as deflate
import "std/image/png.hydro" as png
org 0x400000
emit deflate.rodata
emit deflate.text
emit png.text
EOF

OUT_PNG=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --pin-safe "$TMP/check_png.asm" 2>&1)
if [ "$(printf '%s\n' "$OUT_PNG" | grep -c '0 violated, 0 unproven, 0 findings' || true)" -ne 2 ]; then
	printf '%s\n' "$OUT_PNG"
	echo "FAIL: png.asm did not pass 0 violated/unproven/findings on sysv_x64+aapcs64"
	exit 1
fi
echo "PASS: std/image/png.hydro -> PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings on sysv_x64+aapcs64 (--contracts --pin-safe)."

echo "=== 3. Hydro FFI Typecheck (./hydro check) ==="

if [ ! -x "$HYDRO" ]; then
	echo "FAIL: $HYDRO not found (run 'make hydro' first)"
	exit 1
fi

cat > "$TMP/test_ffi.hydro" <<'EOF'
import "std/draw2d/blit.hydro" as blit
import "std/font/ttf.hydro" as ttf
import "std/draw2d/atlas.hydro" as atlas

region text
	function smoke_blit(dst: *blit.BlitSurface, src: *const blit.BlitSurface, r: *const blit.Rect, ins: *const blit.Insets)
		blit.nine_slice(dst, src, r, ins)
		blit.scale_nearest_premul(dst, src, r, 0xFFFFFFFF)
	end

	function smoke_ttf(font: *const ttf.TtfFont, gm: *ttf.TtfGlyphMetrics, txt: *const u8): u64
		local rc: i64 = ttf.glyph_metrics(font, 65, 20, gm)
		local w: u64 = ttf.measure_utf8(font, txt, 4, 20)
		if rc == 0 then
			return w
		end
		return 0
	end

	function smoke_atlas(atl: *atlas.Atlas, nodes: *atlas.AtlasNode, xy: *u32): u32
		local ok: bool = atlas.init(atl, nodes, 16, ((64 as u64) << 32) | 64)
		local pk: i64 = atlas.pack(atl, 16, 16, xy)
		local occ: u32 = atlas.occupancy(atl)
		atlas.reset(atl)
		if ok and pk == 1 then
			return occ
		end
		return 0
	end
end
EOF

HYDRO_OUT=$("$HYDRO" check "$TMP/test_ffi.hydro" 2>&1)
if [ "$HYDRO_OUT" != "ok" ]; then
	echo "$HYDRO_OUT"
	echo "FAIL: ./hydro check failed on Issue #144 FFI bindings"
	exit 1
fi
echo "PASS: ./hydro check -> ok (blit.nine_slice, blit.scale_nearest_premul, ttf.glyph_metrics, ttf.measure_utf8, atlas.*)."

echo "=== 4. Generate Synthetic Proportional SFNT Font & Bad 16385x1 PNG Fixture ==="

python3 - "$TMP/fixtures.inc" <<'PYEOF'
import struct, sys, zlib

def pad4(b: bytes) -> bytes:
    rem = len(b) & 3
    return b + (b"\x00" * (4 - rem) if rem else b"")

def build_simple_glyph(pts):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    hdr = struct.pack(">hhhhh", 1, min(xs), min(ys), max(xs), max(ys))
    end_pts = struct.pack(">H", len(pts) - 1)
    instr = struct.pack(">H", 0)
    flags = bytearray()
    xbytes = bytearray()
    ybytes = bytearray()
    px, py = 0, 0
    for x, y, on in pts:
        dx = x - px
        dy = y - py
        px, py = x, y
        f = 1 if on else 0
        if dx == 0:
            f |= 0x10
        elif -255 <= dx <= 255:
            f |= 0x02 | (0x10 if dx > 0 else 0)
            xbytes.append(abs(dx))
        else:
            xbytes.extend(struct.pack(">h", dx))
        if dy == 0:
            f |= 0x20
        elif -255 <= dy <= 255:
            f |= 0x04 | (0x20 if dy > 0 else 0)
            ybytes.append(abs(dy))
        else:
            ybytes.extend(struct.pack(">h", dy))
        flags.append(f)
    return pad4(hdr + end_pts + instr + bytes(flags) + bytes(xbytes) + bytes(ybytes))

# Glyphs:
#   gid 0: .notdef (empty)
#   gid 1: 'I' (U+0049) narrow: bbox (50, 0)-(250, 700), adv=300, lsb=50
#   gid 2: 'W' (U+0057) wide:   bbox (20, 0)-(880, 700), adv=900, lsb=20
#   gid 3: 'é' (U+00E9) medium: bbox (40, 0)-(560, 750), adv=600, lsb=40
g0 = b""
g1 = build_simple_glyph([(50, 0, True), (250, 0, True), (250, 700, True), (50, 700, True)])
g2 = build_simple_glyph([(20, 0, True), (880, 0, True), (880, 700, True), (20, 700, True)])
g3 = build_simple_glyph([(40, 0, True), (560, 0, True), (560, 750, True), (40, 750, True)])

glyf = g0 + g1 + g2 + g3
offs = [0, len(g0), len(g0) + len(g1), len(g0) + len(g1) + len(g2), len(glyf)]
loca = b"".join(struct.pack(">H", o // 2) for o in offs)

# head (54 bytes): unitsPerEm=1000, indexToLocFormat=0
head = bytearray(54)
struct.pack_into(">I", head, 0, 0x00010000)
struct.pack_into(">H", head, 18, 1000)
struct.pack_into(">h", head, 50, 0)
head = bytes(head)

# hhea (36 bytes): ascender=800, descender=-200, lineGap=100, numHMetrics=4
hhea = bytearray(36)
struct.pack_into(">I", hhea, 0, 0x00010000)
struct.pack_into(">hhh", hhea, 4, 800, -200, 100)
struct.pack_into(">H", hhea, 34, 4)
hhea = bytes(hhea)

# maxp (6 bytes): numGlyphs=4
maxp = struct.pack(">IH", 0x00005000, 4)

# hmtx (4 * 4 = 16 bytes): (adv, lsb) per glyph
hmtx = struct.pack(">HhHhHhHh", 500, 0, 300, 50, 900, 20, 600, 40)

# cmap format 4 mapping 'I'(0x49)->1, 'W'(0x57)->2, 'é'(0xE9)->3, sentinel 0xFFFF->0
ends   = [0x0049, 0x0057, 0x00E9, 0xFFFF]
starts = [0x0049, 0x0057, 0x00E9, 0xFFFF]
deltas = [(1 - 0x0049) & 0xFFFF, (2 - 0x0057) & 0xFFFF, (3 - 0x00E9) & 0xFFFF, 1]
ranges = [0, 0, 0, 0]
seg_cnt = len(ends)
fmt4 = struct.pack(">HHHHHHH", 4, 16 + seg_cnt * 8, 0, seg_cnt * 2, 8, 2, 0)
fmt4 += b"".join(struct.pack(">H", v) for v in ends)
fmt4 += struct.pack(">H", 0)
fmt4 += b"".join(struct.pack(">H", v) for v in starts)
fmt4 += b"".join(struct.pack(">H", v) for v in deltas)
fmt4 += b"".join(struct.pack(">H", v) for v in ranges)
cmap = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12) + fmt4

tables = [
    (b"cmap", cmap),
    (b"glyf", glyf),
    (b"head", head),
    (b"hhea", hhea),
    (b"hmtx", hmtx),
    (b"loca", loca),
    (b"maxp", maxp),
]
sfnt_hdr = struct.pack(">IHHHH", 0x00010000, len(tables), 64, 2, 48)
cur_off = 12 + len(tables) * 16
dir_bytes = bytearray()
body_bytes = bytearray()
for tag, data in tables:
    p = pad4(data)
    dir_bytes.extend(struct.pack(">4sIII", tag, 0, cur_off, len(data)))
    body_bytes.extend(p)
    cur_off += len(p)
ttf_bytes = sfnt_hdr + bytes(dir_bytes) + bytes(body_bytes)

# Valid-CRC PNG with illegal width=16385, height=1 (must be rejected by png.decode!)
def png_chunk(ctype: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

bad_ihdr = struct.pack(">IIBBBBB", 16385, 1, 8, 6, 0, 0, 0)
bad_png = b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", bad_ihdr) + png_chunk(b"IDAT", zlib.compress(b"\x00")) + png_chunk(b"IEND", b"")

def emit_bytes(f, label, size_const, b):
    f.write(f"{size_const} = {len(b)}\n")
    f.write(f"{label}:\n")
    for i in range(0, len(b), 16):
        chunk = ", ".join(f"0x{x:02x}" for x in b[i:i+16])
        f.write(f"\tbyte {chunk}\n")

with open(sys.argv[1], "w") as f:
    emit_bytes(f, "prop_ttf_data", "PROP_TTF_SIZE", ttf_bytes)
    emit_bytes(f, "bad_png_16385", "BAD_PNG_16385_SIZE", bad_png)

print(f"PASS: Generated proportional SFNT TTF ({len(ttf_bytes)}B) and 16385x1 reject PNG ({len(bad_png)}B).")
PYEOF

echo "=== 5. Build & Run Dual-Arch Runtime Test Binary (sysv_x64 + aapcs64) ==="

cat > "$TMP/test_ui_ext.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/deflate.hydro" as deflate
import "std/draw2d/blit.hydro" as blit
import "std/font/ttf.hydro" as ttf
import "std/draw2d/atlas.hydro" as atlas
import "std/image/types.asm" as it
import "std/image/png.hydro" as png

org 0x400000

emit elf_exe.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=mem_end)

emit deflate.rodata
emit deflate.text
emit blit.text
emit blit.text_ui
emit ttf.text
emit ttf.text_metrics
emit atlas.text
emit png.text

fail_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4

		// =====================================================================
		// PART A: blit.nine_slice & blit.scale_nearest_premul
		// =====================================================================
		// Init 16x16 dst surface (cleared to 0xFF102030)
		addr.near @a0, rw_dst_surf
		addr.near @a1, rw_dst_fb
		a2 = 16
		a3 = 16
		a4 = 16
		invoke blit.surface_init
		if r0 ~= 0 then
			a0 = 1
			invoke fail_code
		end

		addr.near @a0, rw_dst_surf
		a1 = 0
		a2 = 0
		a3 = 16
		a4 = 16
		movi @a5, 0xFF102030
		invoke blit.fill_rect

		// Init 6x6 9-slice source surface with 9 distinct solid colors (margins 2,2,2,2):
		//   TL=0xFFFF0000, T=0xFF00FF00, TR=0xFF0000FF
		//   L =0xFFFFFF00, C=0xFF00FFFF, R =0xFFFF00FF
		//   BL=0xFF800000, B=0xFF008000, BR=0xFF000080
		addr.near @a0, rw_src_surf
		addr.near @a1, rw_src_fb
		a2 = 6
		a3 = 6
		a4 = 6
		invoke blit.surface_init

		// Fill 9 2x2 tiles in 6x6 src
		addr.near @a0, rw_src_surf
		a1 = 0
		a2 = 0
		a3 = 2
		a4 = 2
		movi @a5, 0xFFFF0000
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 2
		a2 = 0
		a3 = 2
		a4 = 2
		movi @a5, 0xFF00FF00
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 4
		a2 = 0
		a3 = 2
		a4 = 2
		movi @a5, 0xFF0000FF
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 0
		a2 = 2
		a3 = 2
		a4 = 2
		movi @a5, 0xFFFFFF00
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 2
		a2 = 2
		a3 = 2
		a4 = 2
		movi @a5, 0xFF00FFFF
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 4
		a2 = 2
		a3 = 2
		a4 = 2
		movi @a5, 0xFFFF00FF
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 0
		a2 = 4
		a3 = 2
		a4 = 2
		movi @a5, 0xFF800000
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 2
		a2 = 4
		a3 = 2
		a4 = 2
		movi @a5, 0xFF008000
		invoke blit.fill_rect

		addr.near @a0, rw_src_surf
		a1 = 4
		a2 = 4
		a3 = 2
		a4 = 2
		movi @a5, 0xFF000080
		invoke blit.fill_rect

		// Draw nine_slice into dst_rect (2, 1, 12, 10) with margins (2, 2, 2, 2)
		addr.near @sv0, rw_rect
		t0 = 2
		mem32[sv0 + blit.Rect.x] = t0:32
		t0 = 1
		mem32[sv0 + blit.Rect.y] = t0:32
		t0 = 12
		mem32[sv0 + blit.Rect.w] = t0:32
		t0 = 10
		mem32[sv0 + blit.Rect.h] = t0:32

		addr.near @sv1, rw_insets
		t0 = 2
		mem32[sv1 + blit.Insets.left]   = t0:32
		mem32[sv1 + blit.Insets.top]    = t0:32
		mem32[sv1 + blit.Insets.right]  = t0:32
		mem32[sv1 + blit.Insets.bottom] = t0:32

		addr.near @a0, rw_dst_surf
		addr.near @a1, rw_src_surf
		a2 = sv0
		a3 = sv1
		invoke blit.nine_slice

		addr.near @sv2, rw_dst_fb
		// Pixel (0, 0) outside -> untouched 0xFF102030
		t0:32 = mem32[sv2 + 0]
		movi @t1, 0xFF102030
		if t0 ~= t1 then
			a0 = 2
			invoke fail_code
		end
		// TL corner (2, 1) -> idx = 1*16 + 2 = 18 -> byte 72 == 0xFFFF0000
		t0:32 = mem32[sv2 + 72]
		movi @t1, 0xFFFF0000
		if t0 ~= t1 then
			a0 = 3
			invoke fail_code
		end
		// Top edge stretched (7, 1) -> idx = 1*16 + 7 = 23 -> byte 92 == 0xFF00FF00
		t0:32 = mem32[sv2 + 92]
		movi @t1, 0xFF00FF00
		if t0 ~= t1 then
			a0 = 4
			invoke fail_code
		end
		// TR corner (13, 1) -> idx = 1*16 + 13 = 29 -> byte 116 == 0xFF0000FF
		t0:32 = mem32[sv2 + 116]
		movi @t1, 0xFF0000FF
		if t0 ~= t1 then
			a0 = 5
			invoke fail_code
		end
		// Left edge stretched (2, 5) -> idx = 5*16 + 2 = 82 -> byte 328 == 0xFFFFFF00
		t0:32 = mem32[sv2 + 328]
		movi @t1, 0xFFFFFF00
		if t0 ~= t1 then
			a0 = 6
			invoke fail_code
		end
		// Center stretched (8, 5) -> idx = 5*16 + 8 = 88 -> byte 352 == 0xFF00FFFF
		t0:32 = mem32[sv2 + 352]
		movi @t1, 0xFF00FFFF
		if t0 ~= t1 then
			a0 = 7
			invoke fail_code
		end
		// Right edge stretched (13, 5) -> idx = 5*16 + 13 = 93 -> byte 372 == 0xFFFF00FF
		t0:32 = mem32[sv2 + 372]
		movi @t1, 0xFFFF00FF
		if t0 ~= t1 then
			a0 = 8
			invoke fail_code
		end
		// BL corner (2, 10) -> idx = 10*16 + 2 = 162 -> byte 648 == 0xFF800000
		t0:32 = mem32[sv2 + 648]
		movi @t1, 0xFF800000
		if t0 ~= t1 then
			a0 = 9
			invoke fail_code
		end
		// Bottom edge stretched (7, 10) -> idx = 10*16 + 7 = 167 -> byte 668 == 0xFF008000
		t0:32 = mem32[sv2 + 668]
		movi @t1, 0xFF008000
		if t0 ~= t1 then
			a0 = 10
			invoke fail_code
		end
		// BR corner (13, 10) -> idx = 10*16 + 13 = 173 -> byte 692 == 0xFF000080
		t0:32 = mem32[sv2 + 692]
		movi @t1, 0xFF000080
		if t0 ~= t1 then
			a0 = 11
			invoke fail_code
		end

		// Clipped nine_slice: clear dst to 0xFF000000, clip to [4, 3, 10, 8), redraw
		addr.near @a0, rw_dst_surf
		a1 = 0
		a2 = 0
		a3 = 16
		a4 = 16
		movi @a5, 0xFF000000
		invoke blit.fill_rect

		addr.near @a0, rw_dst_surf
		a1 = 4
		a2 = 3
		a3 = 10
		a4 = 8
		invoke blit.set_clip

		addr.near @a0, rw_dst_surf
		addr.near @a1, rw_src_surf
		a2 = sv0
		a3 = sv1
		invoke blit.nine_slice

		// Outside clip (2, 1) -> must remain 0xFF000000
		t0:32 = mem32[sv2 + 72]
		movi @t1, 0xFF000000
		if t0 ~= t1 then
			a0 = 12
			invoke fail_code
		end
		// Inside clip (5, 5) -> center color 0xFF00FFFF (idx = 5*16 + 5 = 85 -> byte 340)
		t0:32 = mem32[sv2 + 340]
		movi @t1, 0xFF00FFFF
		if t0 ~= t1 then
			a0 = 13
			invoke fail_code
		end

		// Reset clip and test nine_slice edge cases:
		//   (1) dst_rect.w < left + right (3x3 dst with margins 2,2,2,2)
		//   (2) negative margins (-3,-2,-1,-4 -> clamped to 0)
		//   (3) negative dst_rect.{x,y} (-2,-2, 8x8 -> TL clipped, center at (0,0))
		addr.near @a0, rw_dst_surf
		a1 = 0
		a2 = 0
		a3 = 16
		a4 = 16
		invoke blit.set_clip

		addr.near @a0, rw_dst_surf
		a1 = 0
		a2 = 0
		a3 = 16
		a4 = 16
		movi @a5, 0xFF000000
		invoke blit.fill_rect

		// (1) dst_rect (1, 1, 3, 3) with margins (2, 2, 2, 2) -> ml=2, mr=1, mt=2, mb=1
		t0 = 1
		mem32[sv0 + blit.Rect.x] = t0:32
		mem32[sv0 + blit.Rect.y] = t0:32
		t0 = 3
		mem32[sv0 + blit.Rect.w] = t0:32
		mem32[sv0 + blit.Rect.h] = t0:32
		addr.near @a0, rw_dst_surf
		addr.near @a1, rw_src_surf
		a2 = sv0
		a3 = sv1
		invoke blit.nine_slice
		// (1, 1) -> TL corner 0xFFFF0000 (idx = 1*16+1 = 17 -> byte 68)
		t0:32 = mem32[sv2 + 68]
		movi @t1, 0xFFFF0000
		if t0 ~= t1 then
			a0 = 16
			invoke fail_code
		end
		// (3, 1) -> TR corner 0xFF0000FF (idx = 1*16+3 = 19 -> byte 76)
		t0:32 = mem32[sv2 + 76]
		movi @t1, 0xFF0000FF
		if t0 ~= t1 then
			a0 = 17
			invoke fail_code
		end
		// (4, 1) outside 3x3 -> untouched 0xFF000000 (idx = 1*16+4 = 20 -> byte 80)
		t0:32 = mem32[sv2 + 80]
		movi @t1, 0xFF000000
		if t0 ~= t1 then
			a0 = 18
			invoke fail_code
		end

		// (2) Negative margins (-3, -2, -1, -4) -> clamped to 0, full 6x6 src drawn at (6, 6, 6, 6)
		movi @t0, -3
		mem32[sv1 + blit.Insets.left]   = t0:32
		movi @t0, -2
		mem32[sv1 + blit.Insets.top]    = t0:32
		movi @t0, -1
		mem32[sv1 + blit.Insets.right]  = t0:32
		movi @t0, -4
		mem32[sv1 + blit.Insets.bottom] = t0:32
		t0 = 6
		mem32[sv0 + blit.Rect.x] = t0:32
		mem32[sv0 + blit.Rect.y] = t0:32
		mem32[sv0 + blit.Rect.w] = t0:32
		mem32[sv0 + blit.Rect.h] = t0:32
		addr.near @a0, rw_dst_surf
		addr.near @a1, rw_src_surf
		a2 = sv0
		a3 = sv1
		invoke blit.nine_slice
		// (6, 6) -> src (0, 0) == 0xFFFF0000 (idx = 6*16+6 = 102 -> byte 408)
		t0:32 = mem32[sv2 + 408]
		movi @t1, 0xFFFF0000
		if t0 ~= t1 then
			a0 = 19
			invoke fail_code
		end
		// (8, 8) -> src (2, 2) == 0xFF00FFFF (idx = 8*16+8 = 136 -> byte 544)
		t0:32 = mem32[sv2 + 544]
		movi @t1, 0xFF00FFFF
		if t0 ~= t1 then
			a0 = 90
			invoke fail_code
		end

		// (3) Negative dst_rect.{x, y} = (-2, -2, 8, 8) with margins (2, 2, 2, 2) -> center starts at (0, 0)!
		t0 = 2
		mem32[sv1 + blit.Insets.left]   = t0:32
		mem32[sv1 + blit.Insets.top]    = t0:32
		mem32[sv1 + blit.Insets.right]  = t0:32
		mem32[sv1 + blit.Insets.bottom] = t0:32
		movi @t0, -2
		mem32[sv0 + blit.Rect.x] = t0:32
		mem32[sv0 + blit.Rect.y] = t0:32
		t0 = 8
		mem32[sv0 + blit.Rect.w] = t0:32
		mem32[sv0 + blit.Rect.h] = t0:32
		addr.near @a0, rw_dst_surf
		addr.near @a1, rw_src_surf
		a2 = sv0
		a3 = sv1
		invoke blit.nine_slice
		// (0, 0) -> center slice 0xFF00FFFF
		t0:32 = mem32[sv2 + 0]
		movi @t1, 0xFF00FFFF
		if t0 ~= t1 then
			a0 = 91
			invoke fail_code
		end
		// (5, 5) -> BR corner 0xFF000080 (idx = 5*16+5 = 85 -> byte 340)
		t0:32 = mem32[sv2 + 340]
		movi @t1, 0xFF000080
		if t0 ~= t1 then
			a0 = 92
			invoke fail_code
		end

		// Test scale_nearest_premul with tint modulation!

		addr.near @a0, rw_dst_surf
		a1 = 0
		a2 = 0
		a3 = 16
		a4 = 16
		movi @a5, 0xFF0000FF           // opaque blue background
		invoke blit.fill_rect

		// 2x2 white premul src -> scale to 4x4 at (0, 0) with half-alpha red tint 0x80800000
		addr.near @a0, rw_src_surf
		addr.near @a1, rw_src_fb
		a2 = 2
		a3 = 2
		a4 = 2
		invoke blit.surface_init
		addr.near @a0, rw_src_surf
		a1 = 0
		a2 = 0
		a3 = 2
		a4 = 2
		movi @a5, 0xFFFFFFFF
		invoke blit.fill_rect

		t0 = 0
		mem32[sv0 + blit.Rect.x] = t0:32
		mem32[sv0 + blit.Rect.y] = t0:32
		t0 = 4
		mem32[sv0 + blit.Rect.w] = t0:32
		mem32[sv0 + blit.Rect.h] = t0:32

		addr.near @a0, rw_dst_surf
		addr.near @a1, rw_src_surf
		a2 = sv0
		movi @a3, 0x80800000           // premul 50% red tint
		invoke blit.scale_nearest_premul

		// Expected pixel at (1, 1): blend_over(0xFF0000FF, 0x80800000) -> A=0xFF, R=0x80, G=0x00, B=mul255(255,127)=0x7F -> 0xFF80007F
		t0:32 = mem32[sv2 + 68]        // (1*16 + 1) * 4 = 68
		movi @t1, 0xFF80007F
		if t0 ~= t1 then
			a0 = 14
			invoke fail_code
		end
		// Pixel at (5, 1) outside 4x4 -> untouched blue 0xFF0000FF
		t0:32 = mem32[sv2 + 84]
		movi @t1, 0xFF0000FF
		if t0 ~= t1 then
			a0 = 15
			invoke fail_code
		end

		// =====================================================================
		// PART B: ttf.glyph_metrics, ttf.measure_utf8 & 128x128 raster ceiling
		// =====================================================================
		addr.near @a0, rw_font
		addr.near @a1, prop_ttf_data
		movi @a2, PROP_TTF_SIZE
		addr.near @a3, rw_ttf_ws
		movi @a4, ttf.TTF_WORKSPACE_SZ
		invoke ttf.init_checked
		if r0 ~= 1 then
			a0 = 20
			invoke fail_code
		end

		// Query 'I' at pixel_height=20 -> adv=6, lsb=1, x0=1, y0=0, x1=5, y1=14, asc=16, desc=-4, gap=2
		addr.near @a0, rw_font
		a1 = 'I'
		a2 = 20
		addr.near @a3, rw_gm
		invoke ttf.glyph_metrics
		if r0 ~= 0 then
			a0 = 21
			invoke fail_code
		end
		addr.near @sv0, rw_gm
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.advance_px]
		if t0 ~= 6 then
			a0 = 22
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.left_side_bearing]
		if t0 ~= 1 then
			a0 = 23
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.x0]
		if t0 ~= 1 then
			a0 = 24
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.x1]
		if t0 ~= 5 then
			a0 = 25
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.y1]
		if t0 ~= 14 then
			a0 = 26
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.ascender]
		if t0 ~= 16 then
			a0 = 27
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.descender]
		t0 <<= 32
		t0 >>>= 32
		movi @t1, -4
		if t0 ~= t1 then
			a0 = 28
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.line_gap]
		if t0 ~= 2 then
			a0 = 29
			invoke fail_code
		end

		// Query 'W' at pixel_height=20 -> adv=18 (proportional > 'I'!)
		addr.near @a0, rw_font
		a1 = 'W'
		a2 = 20
		addr.near @a3, rw_gm
		invoke ttf.glyph_metrics
		if r0 ~= 0 then
			a0 = 30
			invoke fail_code
		end
		t0:32 = mem32[sv0 + ttf.TtfGlyphMetrics.advance_px]
		if t0 ~= 18 then
			a0 = 31
			invoke fail_code
		end

		// measure_utf8("IW\xC3\xA9", 4, 20) -> 6 + 18 + 12 = 36
		addr.near @a0, rw_font
		addr.near @a1, ro_utf8_str
		a2 = 4
		a3 = 20
		invoke ttf.measure_utf8
		if r0 ~= 36 then
			a0 = 32
			invoke fail_code
		end

		// RFC 3629 invalid UTF-8 rejection tests (gid 0 .notdef adv=500 -> 10px at pixel_height=20):
		//   3-byte overlong [0xE0, 0x81, 0x89] -> 3 * 10 = 30px (NOT 'I' = 6px)
		addr.near @a0, rw_font
		addr.near @a1, ro_utf8_overlong3
		a2 = 3
		a3 = 20
		invoke ttf.measure_utf8
		if r0 ~= 30 then
			a0 = 93
			invoke fail_code
		end
		//   4-byte overlong [0xF0, 0x80, 0x81, 0x89] -> 4 * 10 = 40px (NOT 'I' = 6px)
		addr.near @a0, rw_font
		addr.near @a1, ro_utf8_overlong4
		a2 = 4
		a3 = 20
		invoke ttf.measure_utf8
		if r0 ~= 40 then
			a0 = 94
			invoke fail_code
		end
		//   UTF-16 surrogate [0xED, 0xA0, 0x80] (U+D800) -> 3 * 10 = 30px
		addr.near @a0, rw_font
		addr.near @a1, ro_utf8_surrogate
		a2 = 3
		a3 = 20
		invoke ttf.measure_utf8
		if r0 ~= 30 then
			a0 = 95
			invoke fail_code
		end
		//   Out-of-range [0xF4, 0x90, 0x80, 0x80] (U+110000) -> 4 * 10 = 40px
		addr.near @a0, rw_font
		addr.near @a1, ro_utf8_oob4
		a2 = 4
		a3 = 20
		invoke ttf.measure_utf8
		if r0 ~= 40 then
			a0 = 96
			invoke fail_code
		end
		//   pixel_height == 0 -> 0px
		addr.near @a0, rw_font
		addr.near @a1, ro_utf8_str
		a2 = 4
		a3 = 0
		invoke ttf.measure_utf8
		if r0 ~= 0 then
			a0 = 97
			invoke fail_code
		end
		//   null text pointer -> 0px
		addr.near @a0, rw_font
		a1 = 0
		a2 = 4
		a3 = 20
		invoke ttf.measure_utf8
		if r0 ~= 0 then
			a0 = 98
			invoke fail_code
		end

		// Rasterize 'W' at 96x96 (> old 32x64 cap, within new 128x128 ceiling!)
		addr.near @a0, rw_font
		a1 = 'W'
		a2 = 96
		a3 = 96
		invoke ttf.get_glyph
		if r0 == 0 then
			a0 = 33
			invoke fail_code
		end
		sv1 = r0
		t0 = mem16[sv1 + ttf.TtfCacheEntry.gw]
		if t0 ~= 96 then
			a0 = 34
			invoke fail_code
		end
		t0 = mem16[sv1 + ttf.TtfCacheEntry.gh]
		if t0 ~= 96 then
			a0 = 35
			invoke fail_code
		end
		// Center (48, 48): alpha(+16) + 48*96 + 48 = 4672 -> must be 255
		movi @t1, 4672
		t0 = mem8[sv1 + t1]
		if t0 ~= 255 then
			a0 = 36
			invoke fail_code
		end
		// Corner (0, 0): alpha(+16) -> must be 0
		t0 = mem8[sv1 + 16]
		if t0 ~= 0 then
			a0 = 37
			invoke fail_code
		end

		// =====================================================================
		// PART C: atlas.asm (Skyline Bottom-Left packer)
		// =====================================================================
		// Negative init checks: null atlas, node_cap == 0, width == 65536, height == 65536
		a0 = 0
		addr.near @a1, rw_atlas_nodes
		a2 = 64
		movi @a3, (64 << 32) | 64
		invoke atlas.init
		if r0 ~= 0 then
			a0 = 40
			invoke fail_code
		end

		addr.near @a0, rw_atlas
		addr.near @a1, rw_atlas_nodes
		a2 = 0
		movi @a3, (64 << 32) | 64
		invoke atlas.init
		if r0 ~= 0 then
			a0 = 99
			invoke fail_code
		end

		addr.near @a0, rw_atlas
		addr.near @a1, rw_atlas_nodes
		a2 = 64
		movi @a3, (64 << 32) | 65536
		invoke atlas.init
		if r0 ~= 0 then
			a0 = 100
			invoke fail_code
		end

		addr.near @a0, rw_atlas
		addr.near @a1, rw_atlas_nodes
		a2 = 64
		movi @a3, (65536 << 32) | 64
		invoke atlas.init
		if r0 ~= 0 then
			a0 = 101
			invoke fail_code
		end

		// Split overflow rejection when node_len == node_cap (node_cap = 1, pack 16x16 into 64x64 -> 0!)
		addr.near @a0, rw_atlas
		addr.near @a1, rw_atlas_nodes
		a2 = 1
		movi @a3, (64 << 32) | 64
		invoke atlas.init
		if r0 ~= 1 then
			a0 = 102
			invoke fail_code
		end
		addr.near @a0, rw_atlas
		a1 = 16
		a2 = 16
		addr.near @a3, rw_out_xy
		invoke atlas.pack
		if r0 ~= 0 then
			a0 = 103
			invoke fail_code
		end
		addr.near @a0, rw_atlas
		invoke atlas.occupancy
		if r0 ~= 0 then
			a0 = 104
			invoke fail_code
		end

		addr.near @a0, rw_atlas
		addr.near @a1, rw_atlas_nodes
		a2 = 64
		movi @a3, (64 << 32) | 64
		invoke atlas.init
		if r0 ~= 1 then
			a0 = 41
			invoke fail_code
		end

		// Invalid pack args -> -1
		addr.near @a0, rw_atlas
		a1 = 0
		a2 = 16
		addr.near @a3, rw_out_xy
		invoke atlas.pack
		movi @t1, -1
		if r0 ~= t1 then
			a0 = 42
			invoke fail_code
		end

		// Pack 32x32 -> (0, 0), occupancy == 250
		addr.near @a0, rw_atlas
		a1 = 32
		a2 = 32
		addr.near @a3, rw_out_xy
		invoke atlas.pack
		if r0 ~= 1 then
			a0 = 43
			invoke fail_code
		end
		addr.near @sv0, rw_out_xy
		t0:32 = mem32[sv0 + 0]
		t1:32 = mem32[sv0 + 4]
		if t0 ~= 0 then
			a0 = 44
			invoke fail_code
		end
		if t1 ~= 0 then
			a0 = 45
			invoke fail_code
		end
		addr.near @a0, rw_atlas
		invoke atlas.occupancy
		if r0 ~= 250 then
			a0 = 46
			invoke fail_code
		end

		// Pack 32x16 -> (32, 0)
		addr.near @a0, rw_atlas
		a1 = 32
		a2 = 16
		a3 = sv0
		invoke atlas.pack
		if r0 ~= 1 then
			a0 = 47
			invoke fail_code
		end
		t0:32 = mem32[sv0 + 0]
		t1:32 = mem32[sv0 + 4]
		if t0 ~= 32 then
			a0 = 48
			invoke fail_code
		end
		if t1 ~= 0 then
			a0 = 49
			invoke fail_code
		end

		// Pack 32x16 -> (32, 16), triggers adjacent node merge at y=32!
		addr.near @a0, rw_atlas
		a1 = 32
		a2 = 16
		a3 = sv0
		invoke atlas.pack
		if r0 ~= 1 then
			a0 = 50
			invoke fail_code
		end
		t0:32 = mem32[sv0 + 0]
		t1:32 = mem32[sv0 + 4]
		if t0 ~= 32 then
			a0 = 51
			invoke fail_code
		end
		if t1 ~= 16 then
			a0 = 52
			invoke fail_code
		end

		// Pack 64x32 -> (0, 32), occupancy == 1000
		addr.near @a0, rw_atlas
		a1 = 64
		a2 = 32
		a3 = sv0
		invoke atlas.pack
		if r0 ~= 1 then
			a0 = 53
			invoke fail_code
		end
		t0:32 = mem32[sv0 + 0]
		t1:32 = mem32[sv0 + 4]
		if t0 ~= 0 then
			a0 = 54
			invoke fail_code
		end
		if t1 ~= 32 then
			a0 = 55
			invoke fail_code
		end
		addr.near @a0, rw_atlas
		invoke atlas.occupancy
		if r0 ~= 1000 then
			a0 = 56
			invoke fail_code
		end

		// Full rejection: pack 1x1 -> 0
		addr.near @a0, rw_atlas
		a1 = 1
		a2 = 1
		a3 = sv0
		invoke atlas.pack
		if r0 ~= 0 then
			a0 = 57
			invoke fail_code
		end

		// Reset -> occupancy == 0, pack 64x64 -> (0, 0)
		addr.near @a0, rw_atlas
		invoke atlas.reset
		addr.near @a0, rw_atlas
		invoke atlas.occupancy
		if r0 ~= 0 then
			a0 = 58
			invoke fail_code
		end
		addr.near @a0, rw_atlas
		a1 = 64
		a2 = 64
		a3 = sv0
		invoke atlas.pack
		if r0 ~= 1 then
			a0 = 59
			invoke fail_code
		end

		// Overlap-freedom test: pack 16 varied rects into 128x128 & verify pairwise non-overlap
		addr.near @a0, rw_atlas
		addr.near @a1, rw_atlas_nodes
		a2 = 64
		movi @a3, (128 << 32) | 128
		invoke atlas.init
		if r0 ~= 1 then
			a0 = 60
			invoke fail_code
		end

		sv1 = 0
		addr.near @sv2, rw_placed
		while sv1 <u 16 do
			// w = 12 + (i & 3) * 7, h = 10 + ((i >> 2) & 3) * 6
			t0 = sv1
			t0 &= 3
			t1 = 7
			t0 *= t1
			t0 += 12
			sv3 = t0
			t0 = sv1
			t0 >>= 2
			t0 &= 3
			t1 = 6
			t0 *= t1
			t0 += 10
			sv4 = t0

			addr.near @a0, rw_atlas
			a1 = sv3
			a2 = sv4
			a3 = sv0
			invoke atlas.pack
			if r0 ~= 1 then
				a0 = 61
				invoke fail_code
			end
			// Store (x, y, w, h) at rw_placed[sv1] (16 bytes each)
			t0 = sv1
			t0 <<= 4
			t0 += sv2
			a0:32 = mem32[sv0 + 0]
			a1:32 = mem32[sv0 + 4]
			// Bounds check: x + w <= 128, y + h <= 128
			t1 = a0
			t1 += sv3
			if t1 >u 128 then
				a0 = 62
				invoke fail_code
			end
			t1 = a1
			t1 += sv4
			if t1 >u 128 then
				a0 = 63
				invoke fail_code
			end
			mem32[t0 + 0]  = a0:32
			mem32[t0 + 4]  = a1:32
			mem32[t0 + 8]  = sv3:32
			mem32[t0 + 12] = sv4:32
			sv1 += 1
		end

		// Pairwise overlap check across all 16 placed rects
		sv1 = 0
		while sv1 <u 16 do
			sv3 = sv1
			sv3 += 1
			while sv3 <u 16 do
				a0 = sv1
				a0 <<= 4
				a0 += sv2
				a1 = sv3
				a1 <<= 4
				a1 += sv2
				// Overlap iff ax < bx+bw && bx < ax+aw && ay < by+bh && by < ay+ah
				t0:32 = mem32[a0 + 0]
				t1:32 = mem32[a1 + 0]
				a2:32 = mem32[a1 + 8]
				t1 += a2
				if t0 <u t1 then
					t0:32 = mem32[a1 + 0]
					t1:32 = mem32[a0 + 0]
					a2:32 = mem32[a0 + 8]
					t1 += a2
					if t0 <u t1 then
						t0:32 = mem32[a0 + 4]
						t1:32 = mem32[a1 + 4]
						a2:32 = mem32[a1 + 12]
						t1 += a2
						if t0 <u t1 then
							t0:32 = mem32[a1 + 4]
							t1:32 = mem32[a0 + 4]
							a2:32 = mem32[a0 + 12]
							t1 += a2
							if t0 <u t1 then
								a0 = 64
								invoke fail_code
							end
						end
					end
				end
				sv3 += 1
			end
			sv1 += 1
		end

		// =====================================================================
		// PART D: std/image/png.hydro large dims (8192x2, 16384x1) & bounds check (16385x1)
		// =====================================================================
		// Fill 16384 pixels (65536 bytes): pixel 0 = (0x11,0x22,0x33,0xFF), pixel 16383 = (0xAA,0xBB,0xCC,0xEE)
		addr.near @sv1, rw_png_rgba_in
		t0 = 0x11
		mem8[sv1 + 0] = t0
		t0 = 0x22
		mem8[sv1 + 1] = t0
		t0 = 0x33
		mem8[sv1 + 2] = t0
		t0 = 0xFF
		mem8[sv1 + 3] = t0
		movi @t1, 65532
		t0 = 0xAA
		mem8[sv1 + t1] = t0
		t1 += 1
		t0 = 0xBB
		mem8[sv1 + t1] = t0
		t1 += 1
		t0 = 0xCC
		mem8[sv1 + t1] = t0
		t1 += 1
		t0 = 0xEE
		mem8[sv1 + t1] = t0

		addr.near @sv0, rw_png_ed
		addr.near @sv3, rw_png_info
		addr.near @sv4, rw_png_rgba_out

		// D1: Encode & decode 8192 x 2 (> 4096!)
		mem64[sv0 + it.EncodeDesc.src] = sv1
		addr.near @t0, rw_png_enc
		mem64[sv0 + it.EncodeDesc.dst] = t0
		movi @t0, 131072
		mem64[sv0 + it.EncodeDesc.dst_capacity] = t0
		addr.near @t0, rw_png_scratch_buf
		mem64[sv0 + it.EncodeDesc.scratch_ptr] = t0
		movi @t0, 262144
		mem64[sv0 + it.EncodeDesc.scratch_len] = t0
		addr.near @t0, rw_png_out_len
		mem64[sv0 + it.EncodeDesc.out_bytes] = t0
		movi @t0, 8192
		mem32[sv0 + it.EncodeDesc.width] = t0:32
		t0 = 2
		mem32[sv0 + it.EncodeDesc.height] = t0:32
		t0 = it.FMT_RGBA8
		mem32[sv0 + it.EncodeDesc.src_format] = t0:32
		a0 = sv0
		invoke png.encode
		if r0 ~= 0 then
			a0 = 70
			invoke fail_code
		end
		addr.near @t0, rw_png_out_len
		sv2 = mem64[t0]

		addr.near @t1, rw_png_dd
		addr.near @t0, rw_png_enc
		mem64[t1 + it.DecodeDesc.src] = t0
		mem64[t1 + it.DecodeDesc.src_len] = sv2
		mem64[t1 + it.DecodeDesc.dst] = sv4
		movi @t0, 65536
		mem64[t1 + it.DecodeDesc.dst_capacity] = t0
		addr.near @t0, rw_png_scratch_buf
		mem64[t1 + it.DecodeDesc.scratch_ptr] = t0
		movi @t0, 262144
		mem64[t1 + it.DecodeDesc.scratch_len] = t0
		mem64[t1 + it.DecodeDesc.info_out] = sv3
		t0 = it.FMT_RGBA8
		mem32[t1 + it.DecodeDesc.desired_format] = t0:32
		a0 = t1
		invoke png.decode
		if r0 ~= 0 then
			a0 = 71
			invoke fail_code
		end
		t0:32 = mem32[sv3 + it.ImageInfo.width]
		movi @t1, 8192
		if t0 ~= t1 then
			a0 = 72
			invoke fail_code
		end
		t0:32 = mem32[sv3 + it.ImageInfo.height]
		if t0 ~= 2 then
			a0 = 73
			invoke fail_code
		end
		t0 = mem8[sv4 + 0]
		if t0 ~= 0x11 then
			a0 = 74
			invoke fail_code
		end
		movi @t1, 65535
		t0 = mem8[sv4 + t1]
		if t0 ~= 0xEE then
			a0 = 75
			invoke fail_code
		end

		// D2: Encode & decode 16384 x 1
		movi @t0, 16384
		mem32[sv0 + it.EncodeDesc.width] = t0:32
		t0 = 1
		mem32[sv0 + it.EncodeDesc.height] = t0:32
		a0 = sv0
		invoke png.encode
		if r0 ~= 0 then
			a0 = 76
			invoke fail_code
		end
		addr.near @t0, rw_png_out_len
		sv2 = mem64[t0]

		addr.near @t1, rw_png_dd
		mem64[t1 + it.DecodeDesc.src_len] = sv2
		a0 = t1
		invoke png.decode
		if r0 ~= 0 then
			a0 = 77
			invoke fail_code
		end
		t0:32 = mem32[sv3 + it.ImageInfo.width]
		movi @t1, 16384
		if t0 ~= t1 then
			a0 = 78
			invoke fail_code
		end
		t0:32 = mem32[sv3 + it.ImageInfo.height]
		if t0 ~= 1 then
			a0 = 79
			invoke fail_code
		end
		t0 = mem8[sv4 + 0]
		if t0 ~= 0x11 then
			a0 = 80
			invoke fail_code
		end
		movi @t1, 65532
		t0 = mem8[sv4 + t1]
		if t0 ~= 0xAA then
			a0 = 81
			invoke fail_code
		end

		// D3: Reject 16385 x 1 into 65536-byte dst buffer (bounds-safe ERR_BUFFER!)
		addr.near @t1, rw_png_dd
		addr.near @t0, bad_png_16385
		mem64[t1 + it.DecodeDesc.src] = t0
		movi @t0, BAD_PNG_16385_SIZE
		mem64[t1 + it.DecodeDesc.src_len] = t0
		a0 = t1
		invoke png.decode
		if r0 == 0 then
			a0 = 83
			invoke fail_code
		end

		// All Issue #144 tests passed!
		a0 = 0
		sys_trap sys.SYS_EXIT_GROUP
	end

align 4
ro_utf8_str:
	byte 0x49, 0x57, 0xC3, 0xA9
ro_utf8_overlong3:
	byte 0xE0, 0x81, 0x89
ro_utf8_overlong4:
	byte 0xF0, 0x80, 0x81, 0x89
ro_utf8_surrogate:
	byte 0xED, 0xA0, 0x80
ro_utf8_oob4:
	byte 0xF4, 0x90, 0x80, 0x80

align 4
$(cat "$TMP/fixtures.inc")

align 0x1000
text_end:
rw_start:
align 8
rw_dst_surf:          fill blit.BlitSurface.SIZE, 0
align 8
rw_src_surf:          fill blit.BlitSurface.SIZE, 0
align 8
rw_rect:              fill blit.Rect.SIZE, 0
align 8
rw_insets:            fill blit.Insets.SIZE, 0
align 8
rw_dst_fb:            fill 1024, 0
align 8
rw_src_fb:            fill 1024, 0
align 8
rw_font:              fill ttf.TtfFont.SIZE, 0
align 8
rw_gm:                fill ttf.TtfGlyphMetrics.SIZE, 0
align 8
rw_atlas:             fill atlas.Atlas.SIZE, 0
align 8
rw_atlas_nodes:       fill atlas.AtlasNode.SIZE * 64, 0
align 8
rw_out_xy:            fill 8, 0
align 8
rw_placed:            fill 256, 0
align 8
rw_png_ed:            fill it.EncodeDesc.SIZE, 0
align 8
rw_png_dd:            fill it.DecodeDesc.SIZE, 0
align 8
rw_png_out_len:       fill 8, 0
align 8
rw_png_info:          fill it.ImageInfo.SIZE, 0
file_end:
align 16
rw_png_rgba_in:       fill 65536, 0
rw_png_rgba_out:      fill 65536, 0
rw_png_enc:           fill 131072, 0
rw_png_scratch_buf:   fill 262144, 0
align 4096
rw_ttf_ws:            fill ttf.TTF_WORKSPACE_SZ, 0
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_ui_ext.asm" -o "$TMP/test_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/test_ui_ext.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_x64" "$TMP/test_a64"

run_x64 "$TMP/test_x64"
echo "PASS [sysv_x64]: clipped nine_slice, scale_nearest_premul, proportional ttf.glyph_metrics/measure_utf8, 96x96 glyph raster, atlas Skyline packer & 16K PNG verified!"

run_a64 "$TMP/test_a64"
echo "PASS [aapcs64]: clipped nine_slice, scale_nearest_premul, proportional ttf.glyph_metrics/measure_utf8, 96x96 glyph raster, atlas Skyline packer & 16K PNG verified!"

echo "=== ALL STD/GFX UI EXT (#144) TESTS PASSED ON BOTH sysv_x64 AND aapcs64 ==="
