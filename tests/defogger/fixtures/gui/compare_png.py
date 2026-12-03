#!/usr/bin/env python3
"""Pure-stdlib PNG decoder and exact/tolerance pixel comparator for defogger-gui golden tests."""
import struct
import sys
import zlib


def decode_png(path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path}: not a PNG")
    pos = 8
    width = height = bit_depth = color_type = None
    idat = bytearray()
    while pos < len(data):
        length, ctype = struct.unpack(">I4s", data[pos : pos + 8])
        chunk = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, bit_depth, color_type, comp, flt, interlace = struct.unpack(
                ">IIBBBBB", chunk
            )
            if bit_depth != 8 or comp != 0 or flt != 0 or interlace != 0:
                raise ValueError(
                    f"{path}: unsupported PNG format depth={bit_depth} ct={color_type} interlace={interlace}"
                )
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    if color_type == 2:
        bpp = 3
    elif color_type == 6:
        bpp = 4
    else:
        raise ValueError(f"{path}: unsupported color_type={color_type}")
    raw = zlib.decompress(bytes(idat))
    stride = width * bpp
    out = bytearray(height * stride)
    prev = bytearray(stride)
    idx = 0
    for y in range(height):
        flt = raw[idx]
        idx += 1
        row = bytearray(raw[idx : idx + stride])
        idx += stride
        if flt == 1:  # Sub
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 0xFF
        elif flt == 2:  # Up
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 0xFF
        elif flt == 3:  # Average
            for i in range(stride):
                a = row[i - bpp] if i >= bpp else 0
                b = prev[i]
                row[i] = (row[i] + ((a + b) >> 1)) & 0xFF
        elif flt == 4:  # Paeth
            for i in range(stride):
                a = row[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 0xFF
        elif flt != 0:
            raise ValueError(f"{path}: unknown PNG filter {flt}")
        out[y * stride : (y + 1) * stride] = row
        prev = row
    if bpp == 4:
        rgb = bytearray(width * height * 3)
        rgb[0::3] = out[0::4]
        rgb[1::3] = out[1::4]
        rgb[2::3] = out[2::4]
        return width, height, bytes(rgb)
    return width, height, bytes(out)


def main():
    if len(sys.argv) < 3:
        print("Usage: compare_png.py dims <png> <W> <H> | eq <got> <golden> [max_diff_px]", file=sys.stderr)
        sys.exit(2)
    cmd = sys.argv[1]
    if cmd == "dims":
        w, h, _ = decode_png(sys.argv[2])
        ew, eh = int(sys.argv[3]), int(sys.argv[4])
        if w != ew or h != eh:
            print(f"[FAIL] {sys.argv[2]}: dims {w}x{h} != expected {ew}x{eh}", file=sys.stderr)
            sys.exit(1)
        print(f"[PASS] {sys.argv[2]}: dims {w}x{h}")
    elif cmd == "eq":
        got_path, gold_path = sys.argv[2], sys.argv[3]
        max_diff = int(sys.argv[4]) if len(sys.argv) > 4 else 0
        gw, gh, gp = decode_png(got_path)
        ew, eh, ep = decode_png(gold_path)
        if gw != ew or gh != eh:
            print(f"[FAIL] {got_path} vs {gold_path}: dims {gw}x{gh} != {ew}x{eh}", file=sys.stderr)
            sys.exit(1)
        if gp == ep:
            print(f"[PASS] {got_path} == {gold_path} ({gw}x{gh}, exact 0 diff)")
            return
        diff_px = 0
        for i in range(0, len(gp), 3):
            if gp[i : i + 3] != ep[i : i + 3]:
                diff_px += 1
        if diff_px > max_diff:
            print(
                f"[FAIL] {got_path} vs {gold_path}: {diff_px} differing pixels (max allowed {max_diff})",
                file=sys.stderr,
            )
            sys.exit(1)
        print(f"[PASS] {got_path} ~= {gold_path} ({gw}x{gh}, {diff_px} diff px <= {max_diff})")
    elif cmd == "neq":
        gw, gh, gp = decode_png(sys.argv[2])
        ew, eh, ep = decode_png(sys.argv[3])
        if gw == ew and gh == eh and gp == ep:
            print(f"[FAIL] {sys.argv[2]} and {sys.argv[3]} are unexpectedly identical", file=sys.stderr)
            sys.exit(1)
        print(f"[PASS] {sys.argv[2]} != {sys.argv[3]} (visual update confirmed)")
    else:
        print(f"Unknown command: {cmd}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
