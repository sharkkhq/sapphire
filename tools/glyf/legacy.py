"""Import GLYF v2 outlines and positioning; never embed the v2 renderer."""
import struct
import sys

from .pack import crc


def block(data, start, length):
    if start + length > len(data):
        raise ValueError('truncated v2 block')
    return data[start:start + length]


def midpoint(a, b):
    return [(a[i] + b[i]) // 2 for i in (0, 1)]


def outline(data):
    if not data:
        return []
    contours, total = struct.unpack_from('<HH', data)
    lengths = struct.unpack_from(f'<{contours}H', data, 4)
    if not contours or sum(lengths) != total or min(lengths) < 3:
        raise ValueError('invalid v2 contour lengths')
    offset = (7 + contours * 2) & ~3
    path = []
    for length in lengths:
        points = list(struct.iter_unpack('<hhBB', block(data, offset, length * 6)))
        offset += length * 6
        if any(on > 1 or flags for _, _, on, flags in points):
            raise ValueError('invalid v2 point flags')
        if points[0][2]:
            first = points.pop(0)[:2]
        elif points[-1][2]:
            first = points.pop()[:2]
        else:
            first = midpoint(points[-1], points[0])
        path.append(['move', *first])
        control = None
        for point in points:
            if point[2]:
                if control:
                    path.append(['quad', *control[:2], *point[:2]])
                else:
                    path.append(['line', *point[:2]])
                control = None
            else:
                if control:
                    path.append(['quad', *control[:2], *midpoint(control, point)])
                control = point
        if control:
            path.append(['quad', *control[:2], *first])
        path.append(['close'])
    return path


def positioning(face, data, kind, names):
    if kind == 0:
        return
    if kind == 2:
        count, = struct.unpack_from('<I', data)
        for left, right, value in struct.iter_unpack('<HHh2x', block(data, 4, count * 8)):
            face['kern'].append([names[left], names[right], value])
        return
    if kind != 1:
        raise ValueError('unknown v2 kerning format')
    rows, cols = struct.unpack_from('<HH', data)
    stride = (len(names) + 3) & ~3
    groups = {}
    for side, size, start in (('L', rows, 8), ('R', cols, 8 + stride)):
        for name, index in zip(names, block(data, start, len(names)), strict=True):
            if index < size:
                groups.setdefault(side + str(index), []).append(name)
    cells = block(data, 8 + stride * 2, rows * cols * 2)
    for i, (value,) in enumerate(struct.iter_unpack('<h', cells)):
        left, right = 'L' + str(i // cols), 'R' + str(i % cols)
        if value and left in groups and right in groups:
            face['classes'][left] = groups[left]
            face['classes'][right] = groups[right]
            face['kern'].append(['@' + left, '@' + right, value])


def read_face(data, strings):
    family, n, m, style, license_start, length = struct.unpack_from('<IHHIIH', data)
    units, ascent, descent = struct.unpack_from('<Hhh', data, 24)
    count, *sections = struct.unpack_from('<11I', data, 48)
    if not 1 <= count <= 65535:
        raise ValueError('invalid v2 glyph count')
    cmap, metrics, paths, kern, msdf = [block(data, *sections[i:i + 2]) for i in range(0, 10, 2)]
    if msdf:
        print('glyf: v2 distance cache omitted; regenerate with atlas', file=sys.stderr)
    names = ['.notdef'] + [f'g{i}' for i in range(1, count)]
    glyphs = {}
    for i, name in enumerate(names):
        advance, start, size = struct.unpack_from('<H14xII', metrics, i * 24)
        glyphs[name] = dict(advance=advance, codes=[], path=outline(block(paths, start, size)), layers=[], fill='nonzero')
    for cp, gid in enumerate(struct.unpack_from('<128H', cmap)):
        if gid:
            glyphs[names[gid]]['codes'].append(cp)
    runs, = struct.unpack_from('<I', cmap, 256)
    previous = 128
    for cp, span, gid in struct.iter_unpack('<III', block(cmap, 260, runs * 12)):
        if cp < previous or not span or cp + span > 0x110000 or gid + span > count:
            raise ValueError('invalid v2 character range')
        previous = cp + span
        for i in range(span):
            if gid + i:
                glyphs[names[gid + i]]['codes'].append(cp + i)
    face = dict(family=bytes(block(strings, family, n)).decode(), name=bytes(block(strings, style, m)).decode(),
                units=units, ascent=ascent, descent=-descent, weight=struct.unpack_from('<H', data, 20)[0],
                glyphs=glyphs, palettes={}, metadata={}, classes={}, kern=[])
    if length:
        face['metadata']['license'] = bytes(block(strings, license_start, length)).decode()
    positioning(face, kern, data[23], names)
    return face


def load(path):
    data = path.read_bytes()
    magic, version, count, flags, size, checksum, start, strings, length = struct.unpack_from('<4sHH6I', data)
    if (magic, version, size, start) != (b'GLYF', 2, len(data), 48) or not 1 <= count <= 16 or flags > 1:
        raise ValueError('invalid v2 header')
    if flags and crc(data[:16] + bytes(4) + data[20:]) != checksum:
        raise ValueError('v2 checksum mismatch')
    pool = block(data, strings, length)
    return [read_face(block(data, offset, size), pool)
            for offset, size in struct.iter_unpack('<II8x', block(data, start, 16 * count))]
