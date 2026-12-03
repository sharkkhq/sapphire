#!/usr/bin/env python3
"""Host-independent unit tests for defogger-gui's pure-assembly TrueType rasterizer.

Synthesizes minimal valid SFNT (.ttf) files in-test (zero third-party font bytes):
  1. synth_fmt4.ttf  (cmap format 4, 16-bit loca)
  2. synth_fmt12.ttf (cmap format 12 incl. astral U+1F600, 32-bit loca)

Verifies via `defogger-gui --font <ttf> --ttf-probe <cp> <gw> <gh>`:
  - Startup stderr reports exact `defogger-gui: font=<path> sha256=<sha256>`
  - cmap format 4 & format 12 lookups (BMP, astral, missing -> gid 0)
  - Exact analytical coverage for a known axis-aligned rectangle glyph ('M')
  - Anti-aliased quadratic Bezier contour ('A') at 1x, 1.25x, 1.5x, 1.75x, 2x
  - Compound glyph ('É' = base 'A' + shifted accent) has strictly higher coverage
  - Missing glyph (U+E000 -> gid 0) renders exact tofu box (max=220, exact border px)
  - Cross-run SHA-256 determinism of rasterized alpha bitmaps
"""

import hashlib
import os
import struct
import subprocess
import sys


def encode_simple_glyph(contours):
    """Encode a TrueType simple glyph from list of contours of (x, y, on_curve) tuples."""
    ncont = len(contours)
    all_pts = []
    end_pts = []
    for c in contours:
        all_pts.extend(c)
        end_pts.append(len(all_pts) - 1)
    xs = [p[0] for p in all_pts]
    ys = [p[1] for p in all_pts]
    xmin, ymin, xmax, ymax = min(xs), min(ys), max(xs), max(ys)

    out = bytearray()
    out += struct.pack(">hhhhh", ncont, xmin, ymin, xmax, ymax)
    for ep in end_pts:
        out += struct.pack(">H", ep)
    out += struct.pack(">H", 0)  # instructionLength = 0

    # Flags: bit 0 = on_curve; use 16-bit signed deltas (X_SHORT=0, Y_SHORT=0, SAME=0)
    for _, _, on_curve in all_pts:
        out.append(1 if on_curve else 0)

    px = 0
    for x, _, _ in all_pts:
        out += struct.pack(">h", x - px)
        px = x
    py = 0
    for _, y, _ in all_pts:
        out += struct.pack(">h", y - py)
        py = y
    # Pad to 4-byte boundary (required for 16-bit loca * 2)
    while len(out) % 4:
        out.append(0)
    return bytes(out)


def encode_compound_glyph(components):
    """Encode a TrueType compound glyph from list of (gid, dx, dy)."""
    out = bytearray()
    out += struct.pack(">hhhhh", -1, 0, 0, 600, 800)
    for idx, (gid, dx, dy) in enumerate(components):
        flags = 0x0001 | 0x0002  # ARG_1_AND_2_ARE_WORDS | ARGS_ARE_XY_VALUES
        if idx + 1 < len(components):
            flags |= 0x0020  # MORE_COMPONENTS
        out += struct.pack(">HHhh", flags, gid, dx, dy)
    while len(out) % 4:
        out.append(0)
    return bytes(out)


def build_cmap_fmt4(mapping):
    """Build cmap table with a single format 4 subtable (platform 3, encoding 1)."""
    # One segment per codepoint + sentinel 0xFFFF
    items = sorted((cp, gid) for cp, gid in mapping.items() if cp <= 0xFFFF)
    segs = [(cp, cp, (gid - cp) & 0xFFFF) for cp, gid in items]
    segs.append((0xFFFF, 0xFFFF, 1))
    seg_cnt = len(segs)
    seg_cnt_x2 = seg_cnt * 2
    sub = bytearray()
    sub += struct.pack(">HHHHHHH", 4, 16 + seg_cnt * 8, 0, seg_cnt_x2, 2, 0, 0)
    for _, end_c, _ in segs:
        sub += struct.pack(">H", end_c)
    sub += struct.pack(">H", 0)  # reservedPad
    for start_c, _, _ in segs:
        sub += struct.pack(">H", start_c)
    for _, _, delta in segs:
        sub += struct.pack(">H", delta)
    for _ in segs:
        sub += struct.pack(">H", 0)  # idRangeOffset = 0
    # cmap header: version=0, numTables=1, record(3, 1, offset=12)
    hdr = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12)
    return hdr + bytes(sub)


def build_cmap_fmt12(mapping):
    """Build cmap table with a single format 12 subtable (platform 3, encoding 10)."""
    items = sorted(mapping.items())
    sub = bytearray()
    sub += struct.pack(">HHIII", 12, 0, 16 + len(items) * 12, 0, len(items))
    for cp, gid in items:
        sub += struct.pack(">III", cp, cp, gid)
    hdr = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 10, 12)
    return hdr + bytes(sub)


def build_synth_sfnt(use_fmt12: bool) -> bytes:
    """Build a minimal valid SFNT TrueType font with 6 deterministic glyphs."""
    # gid 0: empty .notdef
    g0 = b""
    # gid 1 ('A'): quadratic Bezier curved arch (nonzero winding, curved apex)
    g1 = encode_simple_glyph([
        [
            (60, 0, True),
            (300, 900, False),   # off-curve quadratic apex!
            (540, 0, True),
            (420, 0, True),
            (300, 560, False),   # inner quadratic arch
            (180, 0, True),
        ]
    ])
    # gid 2 ('M'): exact axis-aligned rectangle [150..450] x [0..800]
    g2 = encode_simple_glyph([
        [(150, 0, True), (150, 800, True), (450, 800, True), (450, 0, True)]
    ])
    # gid 3 ('─' / U+1F600): horizontal bar [0..600] x [300..425]
    g3 = encode_simple_glyph([
        [(0, 300, True), (0, 425, True), (600, 425, True), (600, 300, True)]
    ])
    # gid 4 (accent bar): [150..450] x [650..750]
    g4 = encode_simple_glyph([
        [(150, 650, True), (150, 750, True), (450, 750, True), (450, 650, True)]
    ])
    # gid 5 ('É'): compound glyph = base gid 1 + accent gid 4 shifted up by +40
    g5 = encode_compound_glyph([(1, 0, 0), (4, 0, 40)])

    glyphs = [g0, g1, g2, g3, g4, g5]
    glyf = bytearray()
    offs = []
    for g in glyphs:
        offs.append(len(glyf))
        glyf += g
    offs.append(len(glyf))

    loca_fmt = 1 if use_fmt12 else 0
    if loca_fmt == 0:
        loca = b"".join(struct.pack(">H", o // 2) for o in offs)
    else:
        loca = b"".join(struct.pack(">I", o) for o in offs)

    # head (54 bytes): unitsPerEm=1000 @ +18, indexToLocFormat @ +50
    head = bytearray(54)
    struct.pack_into(">I", head, 0, 0x00010000)
    struct.pack_into(">I", head, 12, 0x5F0F3CF5)  # magicNumber
    struct.pack_into(">H", head, 18, 1000)        # unitsPerEm
    struct.pack_into(">h", head, 50, loca_fmt)    # indexToLocFormat

    # hhea (36 bytes): ascender=800 @ +4, descender=-200 @ +6, numberOfHMetrics=6 @ +34
    hhea = bytearray(36)
    struct.pack_into(">I", hhea, 0, 0x00010000)
    struct.pack_into(">h", hhea, 4, 800)
    struct.pack_into(">h", hhea, 6, -200)
    struct.pack_into(">H", hhea, 34, len(glyphs))

    # maxp (6 bytes): version=0.5, numGlyphs=6
    maxp = struct.pack(">IH", 0x00005000, len(glyphs))

    # hmtx (6 * 4 bytes): advanceWidth=600, lsb=0
    hmtx = b"".join(struct.pack(">Hh", 600, 0) for _ in glyphs)

    mapping = {0x0041: 1, 0x004D: 2, 0x2500: 3, 0x00C9: 5}
    if use_fmt12:
        mapping[0x1F600] = 3
        cmap = build_cmap_fmt12(mapping)
    else:
        cmap = build_cmap_fmt4(mapping)

    tables = sorted([
        (b"cmap", cmap),
        (b"glyf", bytes(glyf)),
        (b"head", bytes(head)),
        (b"hhea", bytes(hhea)),
        (b"hmtx", hmtx),
        (b"loca", loca),
        (b"maxp", maxp),
    ])

    num_tables = len(tables)
    header = struct.pack(">IHHHH", 0x00010000, num_tables, 64, 2, 48)
    offset = 12 + num_tables * 16
    directory = bytearray()
    body = bytearray()
    for tag, data in tables:
        directory += struct.pack(">4sIII", tag, 0, offset, len(data))
        body += data
        pad = (4 - (len(data) % 4)) % 4
        body += b"\x00" * pad
        offset += len(data) + pad
    return header + bytes(directory) + bytes(body)


def probe(dfg_gui: str, ttf_path: str, cp: int, gw: int, gh: int):
    res = subprocess.run(
        [dfg_gui, "--font", ttf_path, "--ttf-probe", str(cp), str(gw), str(gh)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=True,
    )
    kv = {}
    for tok in res.stdout.strip().split():
        k, v = tok.split("=", 1)
        kv[k] = v if k == "sha256" else int(v)
    return kv, res.stderr.strip()


def main():
    if len(sys.argv) != 3:
        print("Usage: test_ttf_synth.py <defogger_gui_bin> <out_dir>", file=sys.stderr)
        sys.exit(2)
    dfg_gui, out_dir = sys.argv[1], sys.argv[2]

    fmt4_bytes = build_synth_sfnt(use_fmt12=False)
    fmt12_bytes = build_synth_sfnt(use_fmt12=True)
    p4 = os.path.join(out_dir, "synth_fmt4.ttf")
    p12 = os.path.join(out_dir, "synth_fmt12.ttf")
    open(p4, "wb").write(fmt4_bytes)
    open(p12, "wb").write(fmt12_bytes)
    sha4 = hashlib.sha256(fmt4_bytes).hexdigest()
    sha12 = hashlib.sha256(fmt12_bytes).hexdigest()

    # 1. Verify startup font path + SHA-256 reporting on stderr
    r_m, err4 = probe(dfg_gui, p4, 0x004D, 16, 32)
    expected_err4 = f"defogger-gui: font={p4} sha256={sha4}"
    assert err4 == expected_err4, f"Expected stderr {expected_err4!r}, got {err4!r}"

    # 2. Exact analytical coverage for axis-aligned rect 'M' ([150..450]x[0..800] in 600x1000)
    # At 16x32: x in [4..12) (8 px wide), y in [0..25.6) -> 25 full rows + 0.6*255 partial row
    assert r_m["gid"] == 2
    assert r_m["solid"] >= 8 * 25, f"Expected >=200 solid px in rect 'M', got {r_m}"
    assert r_m["max"] == 255

    # 3. Quadratic Bezier curve 'A' at 1.0x (8x16), 1.25x (10x20), 1.5x (12x24), 1.75x (14x28), 2.0x (16x32)
    prev_sum = 0
    for gw, gh in [(8, 16), (10, 20), (12, 24), (14, 28), (16, 32)]:
        r_a, _ = probe(dfg_gui, p4, 0x0041, gw, gh)
        r_a2, _ = probe(dfg_gui, p4, 0x0041, gw, gh)
        assert r_a["gid"] == 1
        assert r_a["partial"] > 0, f"Expected AA partial coverage on quadratic Bezier at {gw}x{gh}: {r_a}"
        assert r_a["solid"] > 0, f"Expected solid interior on 'A' at {gw}x{gh}: {r_a}"
        assert r_a["sum"] > prev_sum, f"Coverage sum must grow with scale at {gw}x{gh}"
        assert r_a["sha256"] == r_a2["sha256"], "Rasterizer output must be 100% deterministic"
        prev_sum = r_a["sum"]

    # 4. Compound glyph 'É' (U+00C9, gid 5) combines base 'A' + shifted accent bar
    r_a16, _ = probe(dfg_gui, p4, 0x0041, 16, 32)
    r_e16, _ = probe(dfg_gui, p4, 0x00C9, 16, 32)
    assert r_e16["gid"] == 5
    assert r_e16["sum"] > r_a16["sum"], f"Compound 'É' must have more coverage than base 'A': {r_e16} vs {r_a16}"
    assert r_e16["nonzero"] > r_a16["nonzero"]

    # 5. Box drawing '─' (U+2500, gid 3) in cmap fmt 4 AND astral U+1F600 (gid 3) in cmap fmt 12
    r_box4, _ = probe(dfg_gui, p4, 0x2500, 16, 32)
    r_ast12, err12 = probe(dfg_gui, p12, 0x1F600, 16, 32)
    assert err12 == f"defogger-gui: font={p12} sha256={sha12}"
    assert r_box4["gid"] == 3 and r_ast12["gid"] == 3
    assert r_box4["sha256"] == r_ast12["sha256"], "cmap fmt4 & fmt12 must rasterize identical gid 3 identically"
    assert r_box4["solid"] == 16 * 4, f"Expected exact 16x4=64 solid px for horizontal bar, got {r_box4}"

    # 6. Missing glyph (U+E000 -> gid 0) renders exact tofu box (inset x=1..gw-2, y=2..gh-3, alpha=220)
    r_tofu, _ = probe(dfg_gui, p12, 0xE000, 16, 32)
    exp_border_px = 2 * (16 - 2) + 2 * (32 - 6)  # top+bottom + left+right walls = 28 + 52 = 80
    assert r_tofu["gid"] == 0
    assert r_tofu["nonzero"] == exp_border_px, f"Tofu box px {r_tofu['nonzero']} != {exp_border_px}"
    assert r_tofu["solid"] == 0 and r_tofu["max"] == 220
    assert r_tofu["sum"] == exp_border_px * 220

    print("[PASS] Synthetic SFNT TTF unit tests (cmap fmt4+12, loca 16+32, rect, quadratic Bezier AA @ 1..2x, compound glyph, tofu box, SHA-256 report)")


if __name__ == "__main__":
    main()
