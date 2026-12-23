"""Offline reference rasterization and row-packed texture pages."""
from math import ceil, floor, hypot
import struct
import zlib

from .distance import field, KINDS
from .pack import crc
from .source import COLOR
from .vex import _resolve_paint

BITS = {'a1': 1, 'a4': 4, 'a8': 8, 'rgba': 32, **{k: v * 8 for k, v in KINDS.items()}}


def _curve(points, polygon, budget):
    # Bound the chord error by the maximum second difference of control points.
    error = max(hypot(a[0] - 2*b[0] + c[0], a[1] - 2*b[1] + c[1])
                for a, b, c in zip(points, points[1:], points[2:]))
    steps = max(1, ceil((error * (len(points) - 1) * (len(points) - 2) * 2) ** .5))
    if steps > budget:
        raise ValueError('curve subdivision budget exceeded')
    for i in range(1, steps):
        t = i / steps
        level = points
        while len(level) > 1:
            level = [(x + (u - x)*t, y + (v - y)*t) for (x, y), (u, v) in zip(level, level[1:])]
        polygon.append(level[0])
    polygon.append(points[-1])


def polygons(path, scale, x, y, budget):
    result = []
    for op, *coords in path:
        points = [((x + u)*scale, -(y + v)*scale) for u, v in zip(coords[::2], coords[1::2])]
        if op == 'move':
            polygon = points
        elif op == 'line':
            polygon.extend(points)
        elif op in ('quad', 'cubic'):
            _curve([polygon[-1], *points], polygon, budget - len(polygon))
        elif op == 'open':
            raise ValueError('open path requires a stroke consumer; use export')
        elif len(set(polygon)) >= 3:
            result.append(polygon)
    return result


def _coverage(contours, width, height, evenodd):
    # 4x4 coverage, half-open top/left scan conversion.
    pixels = bytearray(width * height)
    edges = [(a, b) for polygon in contours for a, b in zip(polygon, polygon[1:] + polygon[:1]) if a[1] != b[1]]
    for row in range(height * 4):
        y = (row + .5) / 4
        crossings = []
        for (x0, y0), (x1, y1) in edges:
            if (y0 <= y) != (y1 <= y):
                x = x0 + (x1 - x0) * (y - y0) / (y1 - y0)
                crossings.append((ceil(x * 4 - .5), 1 if y1 > y0 else -1))
        level = start = 0
        for end, direction in sorted(crossings):
            if (level % 2 if evenodd else level):
                for col in range(max(0, start), min(width * 4, end)):
                    pixels[row // 4 * width + col // 4] += 1
            level += direction
            start = end
    return pixels


def _linear(value):
    value /= 255
    return value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4


def _srgb(value):
    return round(255 * (12.92 * value if value <= .0031308 else 1.055 * value ** (1/2.4) - .055))


LINEAR = tuple(map(_linear, range(256)))


def _paint(face, placements, scale, palette, foreground, budget):
    for item in placements:
        glyph = face['glyphs'][item['glyph']]
        layers = glyph['layers'] or [(item['glyph'], 'current', 0, 0, 255)]
        for name, paint, dx, dy, opacity in layers:
            ink = _resolve_paint(face, paint, palette)
            if ink == 'current':
                ink = foreground
            if not COLOR.fullmatch(ink):
                raise ValueError(f'invalid paint {ink}')
            target = face['glyphs'][name]
            contours = polygons(target['path'], scale, item['x'] + dx, item['y'] + dy, budget)
            if contours:
                rgba = bytes.fromhex(ink[1:] + ('ff' if len(ink) == 7 else ''))
                yield contours, target['fill'] == 'evenodd', rgba, opacity


def _bounds(layers, padding):
    points = [point for contours, *_ in layers for polygon in contours for point in polygon]
    if not points:
        return 0, 0, 1, 1
    xs, ys = zip(*points)
    return (floor(min(xs)) - padding, floor(min(ys)) - padding,
            ceil(max(xs)) + padding, ceil(max(ys)) + padding)


def _shift(contours, x, y):
    return [[(u - x, v - y) for u, v in polygon] for polygon in contours]


def _raster(layers, bounds):
    left, top, right, bottom = bounds
    width = right - left
    pixels = bytearray(4 * width * (bottom - top))
    for contours, evenodd, rgba, opacity in layers:
        x, y, end, base = _bounds([(contours,)], 0)
        mask = _coverage(_shift(contours, x, y), end - x, base - y, evenodd)
        for index, coverage in enumerate(mask):
            if not coverage:
                continue
            row, col = divmod(index, end - x)
            offset = ((row + y - top) * width + col + x - left) * 4
            alpha = coverage * opacity * rgba[3] / (16 * 255 * 255)
            under = pixels[offset + 3] / 255 * (1 - alpha)
            if alpha > 0:
                for i in range(3):
                    light = LINEAR[rgba[i]] * alpha + LINEAR[pixels[offset + i]] * under
                    pixels[offset + i] = _srgb(light / (alpha + under))
                pixels[offset + 3] = round(255 * (alpha + under))
    return pixels


def _chunk(tag, data):
    return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data))


def render(face, placements, ppem, palette, foreground, budget):
    scale = ppem / face['units']
    layers = list(_paint(face, placements, scale, palette, foreground, budget))
    left, top, right, bottom = _bounds(layers, 1)
    left = min(0, left)
    top = min(top, -ceil(face['ascent'] * scale))
    bottom = max(bottom, ceil(face['descent'] * scale))
    right = max(right, ceil(sum(p['advance'] for p in placements) * scale))
    width, height = right - left, bottom - top
    if width * height > budget:
        raise ValueError('render pixel budget exceeded')
    pixels = _raster(layers, (left, top, right, bottom))
    rows = b''.join(b'\0' + pixels[i:i+width*4] for i in range(0, len(pixels), width*4))
    header = struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)
    return b'\x89PNG\r\n\x1a\n' + _chunk(b'IHDR', header) + _chunk(b'IDAT', zlib.compress(rows)) + _chunk(b'IEND', b'')


def atlas(face, ppem, kind, distance, padding, width, palette, foreground, budget):
    if kind in KINDS and padding < distance:
        raise ValueError('distance pages require padding >= distance')
    bits = BITS[kind]
    stride = (width * bits + 7) // 8
    page = bytearray()
    entries = {}
    x = y = height = 0
    for name, glyph in face['glyphs'].items():
        layers = list(_paint(face, [dict(glyph=name, x=0, y=0)], ppem / face['units'], palette, foreground, budget))
        left, top, right, bottom = bounds = _bounds(layers, padding)
        w, h = right - left, bottom - top
        if w > width:
            raise ValueError(f'{name} wider than atlas')
        if x + w > width:
            x, y = 0, height
        height = max(height, y + h)
        if width * height > budget:
            raise ValueError('atlas pixel budget exceeded')
        page.extend(bytes(stride * height - len(page)))
        if kind in KINDS:
            tile = bytes(w * h * KINDS[kind])
            for contours, evenodd, ink, opacity in layers:
                if ink[3] and opacity:
                    layer = field(_shift(contours, left, top), w, h, kind, distance, evenodd)
                    tile = bytes(map(max, tile, layer)) if len(layers) > 1 else layer
        else:
            tile = _raster(layers, bounds)
            if kind != 'rgba':
                tile = tile[3::4]
        for row in range(h):
            offset = (row + y) * stride
            if bits < 8:
                for col in range(w):
                    bit = (x + col) * bits
                    page[offset + bit // 8] |= (tile[row*w + col] >> (8 - bits)) << (8 - bits - bit % 8)
            else:
                size = w * (bits // 8)
                offset += x * (bits // 8)
                page[offset:offset + size] = tile[row*size:(row+1)*size]
        entries[name] = dict(x=x, y=y, width=w, height=h, left=left, top=top, advance=glyph['advance'], codes=glyph['codes'])
        x += w
    return page, dict(format=kind, width=width, height=height, stride=stride, padding=padding, ppem=ppem,
                      units=face['units'], distance=distance if kind in KINDS else 0, glyphs=entries)


def pack_atlas(page, meta):
    tiles = bytearray()
    for glyph in meta['glyphs'].values():
        tiles.extend(struct.pack('<IIIIii', *(glyph[k] for k in ('x', 'y', 'width', 'height', 'left', 'top'))))
    header = struct.pack('<4sHH8I', b'GLYA', 1, tuple(BITS).index(meta['format']) + 1,
                         meta['width'], meta['height'], meta['stride'], meta['ppem'], meta['units'],
                         meta['distance'], meta['padding'], len(meta['glyphs']))
    data = header + tiles + page
    return data + struct.pack('<I', crc(data))
