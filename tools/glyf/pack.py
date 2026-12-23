"""Canonical GLYF 3 writer, range reader and semantic verifier."""
import json
import struct
from copy import deepcopy

from .source import ARITY, COLOR, bake, dump, order, parse, scalar

HEADER = struct.Struct('<4sHHIIII')
ENTRY = struct.Struct('<I4sIII')
METRICS = struct.Struct('<IiiHH')
PAIR = struct.Struct('<IIi')
MAP = struct.Struct('<II')
NODE = struct.Struct('<III')
COMMANDS = tuple(ARITY)
CLASS = 1 << 31


def _crc_entry(value):
    for _ in range(8):
        value = (value >> 1) ^ (0x82f63b78 if value & 1 else 0)
    return value


_CRC = tuple(map(_crc_entry, range(256)))


def crc(data):
    value = 0xffffffff
    for byte in data:
        value = _CRC[(value ^ byte) & 255] ^ (value >> 8)
    return value ^ 0xffffffff


def encode_path(path):
    result = bytearray()
    previous = [0, 0]
    active = False
    for op, *coords in path:
        if len(coords) != ARITY[op] or (op == 'move') == active:
            raise ValueError(f'invalid contour at {op}')
        active = op not in ('close', 'open')
        result.append(COMMANDS.index(op))
        for i, coord in enumerate(coords):
            if not -32768 <= coord <= 32767:
                raise ValueError('coordinate outside signed 16-bit range')
            delta = coord - previous[i % 2]
            previous[i % 2] = coord
            value = (delta << 1) ^ (delta >> 31)
            while value >= 128:
                result.append(128 | (value & 127))
                value >>= 7
            result.append(value)
    if active:
        raise ValueError('unterminated contour')
    return result


def decode_path(data):
    previous = [0, 0]
    path = []
    stream = iter(data)
    for opcode in stream:
        if opcode >= len(COMMANDS):
            raise ValueError('unknown path command')
        op = COMMANDS[opcode]
        command = [op]
        for i in range(ARITY[op]):
            value = 0
            for shift in (0, 7, 14):
                byte = next(stream, None)
                if byte is None:
                    raise ValueError('truncated coordinate')
                value |= (byte & 127) << shift
                if byte < 128:
                    break
            else:
                raise ValueError('invalid coordinate')
            previous[i % 2] += (value >> 1) ^ -(value & 1)
            command.append(previous[i % 2])
        path.append(command)
    return path


def kerning(face):
    ids = {n: i for i, n in enumerate(face['glyphs'], 1)}
    classes = face.get('classes', {})
    for name, members in classes.items():
        if not members or not ids.keys() >= set(members) or len(members) != len(set(members)):
            raise ValueError(f'invalid members in class {name}')
    ids.update(('@' + n, CLASS + i) for i, n in enumerate(classes, 1))
    sides = [{}, {}]
    tables = {}
    for key in ('kern', 'vkern'):
        pairs = {}
        for left, right, adjustment in face.get(key, []):
            a, b = ids[left], ids[right]
            if (a >= CLASS) != (b >= CLASS) or (a, b) in pairs:
                raise ValueError('mixed class/glyph or duplicate kerning pair')
            pairs[a, b] = adjustment
            if a >= CLASS:
                for side, group in enumerate((left, right)):
                    groups = sides[side]
                    index = ids[group] - CLASS
                    if group not in groups:
                        for member in classes[group[1:]]:
                            if member not in face['glyphs'] or groups.setdefault(member, index) != index:
                                raise ValueError(f'unknown or overlapping class member {member}')
                        groups[group] = index
        tables[key] = pairs
    return sides, tables


def trie(face, ids):
    root = {}
    for sequence, name in face.get('sequences', []):
        if len(sequence) < 2:
            raise ValueError('short sequence')
        node = root
        for cp in sequence:
            node = node.setdefault(scalar(cp), {})
        if None in node:
            raise ValueError('duplicate sequence')
        node[None] = ids[name]
    queue = [root]
    data = bytearray()
    for parent, node in enumerate(queue):
        for cp in sorted(k for k in node if k is not None):
            queue.append(node[cp])
            data.extend(NODE.pack(parent, cp, node[cp].get(None, 0)))
    return bytes(data)


def sparse(pairs):
    classes = [(a - CLASS, b - CLASS, value) for (a, b), value in sorted(pairs.items()) if a >= CLASS]
    if not classes or len(classes) > 65535 or any(b > 255 or not -32768 <= v < 32768 for a, b, v in classes):
        return None
    rows = classes[-1][0]
    if 4 + 2 * rows + 3 * len(classes) >= PAIR.size * len(classes):
        return None
    offsets = [0] * (rows + 1)
    cells = bytearray()
    for a, b, value in classes:
        offsets[a] += 1
        cells.extend(struct.pack('<Bh', b, value))
    for i in range(1, len(offsets)):
        offsets[i] += offsets[i - 1]
    return struct.pack(f'<H{rows+1}H', rows, *offsets) + cells


def sparse_pairs(data):
    rows, = struct.unpack_from('<H', data)
    offsets = struct.unpack_from(f'<{rows+1}H', data, 2)
    start = 4 + rows * 2
    if offsets[0] or start + offsets[-1] * 3 != len(data):
        raise ValueError('invalid sparse matrix size')
    for row, (a, b) in enumerate(zip(offsets, offsets[1:]), 1):
        if not a <= b <= offsets[-1]:
            raise ValueError('invalid sparse row')
        for i in range(a, b):
            column, value = struct.unpack_from('<Bh', data, start + i * 3)
            yield CLASS + row, CLASS + column, value


def links(face, ids, costs):
    ranges = bytearray()
    records = bytearray()
    palettes = face['palettes']
    palette = palettes.get('default', palettes[min(palettes)] if palettes else {})
    for name, glyph in face['glyphs'].items():
        start = len(records) // 20
        for child, x, y in glyph.get('components', []):
            records.extend(struct.pack('<IiiIBBH', ids[child], x, y, 0, 0, 255, 0))
        for child, ink, x, y, opacity in glyph.get('layers', []):
            color = palette.get(ink, ink)
            kind = 1 if ink == 'current' else 2
            rgba = 0 if kind == 1 else int(color[1:] + ('ff' if len(color) == 7 else ''), 16)
            records.extend(struct.pack('<IiiIBBH', ids[child], x, y, rgba, kind, opacity, 0))
        ranges.extend(struct.pack('<QII', costs[name], start, len(records) // 20 - start))
    return ranges + records


def sections(face):
    glyphs = face['glyphs']
    if not glyphs or not face['units'] or not face['ascent'] or not 1 <= face['weight'] <= 1000:
        raise ValueError('invalid face metrics or empty face')
    if face.get('axes') or any('deltas' in g for g in glyphs.values()):
        for lo, default, hi in face.get('axes', {}).values():
            if not lo <= default <= hi or lo == hi:
                raise ValueError('invalid axis interval')
        bake(deepcopy(face), {})
    costs = {}
    ids = {n: i for i, n in enumerate(glyphs, 1)}
    for name in order(glyphs):
        glyph = glyphs[name]
        cost = len(glyph['path']) + 1
        for child, x, y in glyph.get('components', []):
            if ids[child] >= ids[name] or glyphs[child].get('layers'):
                raise ValueError('invalid component order or layered component')
            cost += costs[child]
        for child, color, x, y, opacity in glyph.get('layers', []):
            if ids[child] >= ids[name] or not 0 <= opacity <= 255 or glyphs[child].get('layers'):
                raise ValueError('invalid opacity or nested layers')
            if color != 'current' and not COLOR.fullmatch(color):
                if not face['palettes'] or any(color not in p for p in face['palettes'].values()):
                    raise ValueError(f'unknown color {color}')
            cost += costs[child]
        if cost >= 1 << 64:
            raise ValueError('expansion cost overflow')
        costs[name] = cost
    sides, tables = kerning(face)
    mapping = {}
    metrics = bytearray()
    paths = bytearray()
    extras = {}
    for name, glyph in glyphs.items():
        if name.startswith('@') or glyph.get('cells', 1) not in (0, 1, 2):
            raise ValueError('invalid glyph name or cell count')
        for cp in glyph['codes']:
            if scalar(cp) in mapping:
                raise ValueError(f'duplicate mapping U+{cp:04X}')
            mapping[cp] = ids[name]
        metrics.extend(METRICS.pack(len(paths), glyph['advance'], glyph.get('vertical', face['units']),
                                    *(side.get(name, 0) for side in sides)))
        paths.extend(encode_path(glyph['path']))
        extra = {k: v for k, v in glyph.items() if k not in ('codes', 'path', 'advance', 'vertical')
                 and v != [] and v != 'nonzero'}
        if extra:
            extras[name] = extra
    info = struct.pack('<IIIIQ', face['units'], face['ascent'], face['descent'], face['weight'], max(costs.values()))
    meta = {k: face[k] for k in ('name', 'family', 'metadata', 'palettes')}
    meta.update(names=list(ids), classes=list(face.get('classes', {}).items()), axes=face.get('axes', {}), extras=extras)
    yield b'INFO', info
    yield b'META', json.dumps(meta, separators=(',', ':'), ensure_ascii=False, sort_keys=True).encode()
    yield b'CMAP', b''.join(MAP.pack(cp, i) for cp, i in sorted(mapping.items()))
    yield b'GLYP', bytes(metrics)
    yield b'PATH', bytes(paths)
    if any(g.get('fill') == 'evenodd' for g in glyphs.values()):
        yield b'RULE', bytes(g.get('fill') == 'evenodd' for g in glyphs.values())
    labels = sorted({key for glyph in glyphs.values() for role in ('anchor', 'mark') for key in glyph.get(role, {})})
    if labels:
        indices = {key: i for i, key in enumerate(labels, 1)}
        yield b'ANCH', b''.join(struct.pack('<IIhh', ids[name]*2 + kind, indices[key], *position)
                              for name, glyph in glyphs.items() for kind, role in enumerate(('anchor', 'mark'))
                              for key, position in sorted(glyph.get(role, {}).items()))
    if any(g.get('components') or g.get('layers') for g in glyphs.values()):
        yield b'LINK', bytes(links(face, ids, costs))
    for key, pairs in tables.items():
        matrix = sparse(pairs)
        if matrix:
            yield (b'KCLS' if key == 'kern' else b'VCLS'), matrix
            pairs = {pair: value for pair, value in pairs.items() if pair[0] < CLASS}
        if pairs:
            tag = b'KERN' if key == 'kern' else b'VERT'
            yield tag, b''.join(PAIR.pack(*pair, value) for pair, value in sorted(pairs.items()))
    if face.get('sequences'):
        yield b'TRIE', trie(face, ids)


def encode(faces):
    if not faces:
        raise ValueError('empty font')
    chunks = [(i, tag, data) for i, face in enumerate(faces) for tag, data in sections(face)]
    offset = HEADER.size + ENTRY.size * len(chunks)
    directory = bytearray()
    for index, tag, data in chunks:
        directory.extend(ENTRY.pack(index, tag, offset, len(data), crc(data)))
        offset += len(data)
    header = HEADER.pack(b'GLYF', 3, HEADER.size, offset, len(faces), len(chunks), crc(directory))
    return header + directory + b''.join(data for _, _, data in chunks)


def directory(stream):
    magic, version, size, total, count, entries, checksum = HEADER.unpack(stream.read(HEADER.size))
    if (magic, version, size) != (b'GLYF', 3, HEADER.size) or not 0 < count <= entries:
        raise ValueError('invalid GLYF 3 header')
    offset = size + entries * ENTRY.size
    if offset > total or stream.seek(0, 2) != total:
        raise ValueError('invalid GLYF length')
    stream.seek(size)
    raw = stream.read(offset - size)
    if crc(raw) != checksum:
        raise ValueError('directory checksum mismatch')
    chunks = {}
    for face, tag, start, length, digest in ENTRY.iter_unpack(raw):
        if face >= count or (face, tag) in chunks or start != offset or length > total - start:
            raise ValueError('invalid GLYF directory')
        chunks[face, tag] = start, length, digest
        offset += length
    if offset != total or len({f for f, _ in chunks}) != count:
        raise ValueError('incomplete GLYF directory')
    return count, chunks


def read_chunk(stream, entry):
    start, length, digest = entry
    stream.seek(start)
    data = stream.read(length)
    if len(data) != length or crc(data) != digest:
        raise ValueError(f'bad section at {start}')
    return data


def metadata(data):
    try:
        face = json.loads(data)
    except RecursionError as error:
        raise ValueError('excessive metadata nesting') from error
    if not isinstance(face, dict) or not isinstance(face.get('names'), list):
        raise ValueError('invalid face metadata')
    for key in ('extras', 'axes', 'palettes', 'metadata'):
        if not isinstance(face.get(key), dict):
            raise ValueError(f'invalid {key} table')
    for colors in face['palettes'].values():
        if not isinstance(colors, dict):
            raise ValueError('invalid palette')
    for extra in face['extras'].values():
        if not isinstance(extra, dict) or not set(extra) <= {'layers', 'components', 'cells', 'carets', 'fill', 'deltas', 'anchor', 'mark'}:
            raise ValueError('invalid glyph extras')
        for key in ('anchor', 'mark'):
            if not isinstance(extra.get(key, {}), dict):
                raise ValueError('invalid attachment table')
    return face


def decode_face(chunks, budget):
    units, ascent, descent, weight, _ = struct.unpack('<IIIIQ', chunks[b'INFO'])
    face = metadata(chunks[b'META'])
    names = face.pop('names')
    extras = face.pop('extras')
    classes = dict(face.pop('classes'))
    glyphs = {}
    face.update(units=units, ascent=ascent, descent=descent, weight=weight, glyphs=glyphs, classes=classes)
    paths = chunks[b'PATH']
    rows = list(METRICS.iter_unpack(chunks[b'GLYP']))
    if len(rows) != len(names):
        raise ValueError('glyph count mismatch')
    for i, (start, advance, vertical, _, _) in enumerate(rows):
        end = rows[i + 1][0] if i + 1 < len(rows) else len(paths)
        if not start <= end <= len(paths):
            raise ValueError('invalid path range')
        glyph = dict(advance=advance, codes=[], path=decode_path(paths[start:end]), layers=[], fill='nonzero')
        if vertical != units:
            glyph['vertical'] = vertical
        glyph.update(extras.get(names[i], {}))
        glyphs[names[i]] = glyph
    for cp, gid in MAP.iter_unpack(chunks[b'CMAP']):
        if not 1 <= gid <= len(names):
            raise ValueError('invalid mapped glyph')
        glyphs[names[gid - 1]]['codes'].append(scalar(cp))
    keys = {i: name for i, name in enumerate(names, 1)}
    keys.update((CLASS + i, '@' + name) for i, name in enumerate(classes, 1))
    for tag, key in ((b'KERN', 'kern'), (b'VERT', 'vkern')):
        face[key] = [[keys[a], keys[b], v] for a, b, v in PAIR.iter_unpack(chunks.get(tag, b''))]
        matrix = chunks.get(b'KCLS' if key == 'kern' else b'VCLS')
        if matrix:
            face[key].extend([keys[a], keys[b], v] for a, b, v in sparse_pairs(matrix))
    nodes = [(0, 0, 0)]
    for parent, cp, gid in NODE.iter_unpack(chunks.get(b'TRIE', b'')):
        if parent >= len(nodes):
            raise ValueError('invalid sequence parent')
        depth = nodes[parent][2] + 1
        nodes.append((parent, cp, depth))
        if gid:
            budget -= depth
            if budget < 0:
                raise ValueError('sequence expansion budget exceeded')
            sequence = [cp]
            while parent:
                parent, cp, _ = nodes[parent]
                sequence.append(cp)
            face.setdefault('sequences', []).append([sequence[::-1], names[gid - 1]])
    return face, budget


def decode(stream, budget=1_000_000):
    count, entries = directory(stream)
    groups = [{} for _ in range(count)]
    for (index, tag), entry in entries.items():
        groups[index][tag] = read_chunk(stream, entry)
    faces = []
    for chunks in groups:
        face, budget = decode_face(chunks, budget)
        faces.append(face)
    # The source grammar also validates the schema of optional metadata records.
    normalized = parse(dump(faces))
    for face, chunks in zip(normalized, groups, strict=True):
        if dict(sections(face)) != chunks:
            raise ValueError('noncanonical or inconsistent GLYF tables')
    return normalized
