"""GLYFT source, design-space instances and dependency-preserving subsets."""
import re
import shlex


ARITY = {'move': 2, 'line': 2, 'quad': 4, 'cubic': 6, 'close': 0, 'open': 0}
COLOR = re.compile(r'#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?\Z')


def scalar(value):
    if not 0 <= value <= 0x10ffff or 0xd800 <= value <= 0xdfff:
        raise ValueError(f'invalid Unicode scalar {value}')
    return value


def code(token):
    if not re.fullmatch(r'U\+[0-9A-Fa-f]{1,6}', token):
        raise ValueError(f'expected U+hex, got {token}')
    return scalar(int(token[2:], 16))


def unique(table, key, value):
    if not key or key in table or any(c in key for c in '\r\n\0'):
        raise ValueError(f'invalid or duplicate name {key!r}')
    table[key] = value


def parse(source):
    faces = []
    defaults = {}
    face = glyph = palette = None
    header = False
    for number, line in enumerate(source.splitlines(), 1):
        try:
            if not line.strip() or line.lstrip().startswith(('//', '#')):
                continue
            op, *args = shlex.split(line)
            if not header:
                if [op, *args] != ['glyf', '3']:
                    raise ValueError('expected glyf 3')
                header = True
            elif op == 'end' and not args:
                if glyph is not None:
                    glyph = None
                elif palette is not None:
                    palette = None
                elif face is not None:
                    face = None
                else:
                    raise ValueError('unmatched end')
            elif palette is not None:
                value, = args
                if not COLOR.fullmatch(value) or op == 'current':
                    raise ValueError('invalid palette color')
                unique(palette, op, value)
            elif glyph is not None:
                if op in ARITY and len(args) == ARITY[op]:
                    glyph['path'].append([op, *map(int, args)])
                elif op in ('advance', 'vertical', 'cells') and len(args) == 1:
                    glyph[op] = int(args[0])
                elif op == 'fill' and args in (['nonzero'], ['evenodd']):
                    glyph['fill'] = args[0]
                elif op == 'use' and (len(args) == 1 or len(args) == 4 and args[1] == 'at'):
                    glyph.setdefault('components', []).append([args[0], *map(int, args[2:] or [0, 0])])
                elif op == 'layer' and len(args) in (2, 4, 5):
                    name, ink, *rest = args
                    glyph['layers'].append([name, ink, *map(int, rest + ['0', '0', '255'][len(rest):])])
                elif op in ('anchor', 'mark'):
                    key, x, y = args
                    unique(glyph.setdefault(op, {}), key, [int(x), int(y)])
                elif op == 'delta' and len(args) == 5:
                    axis, position, point, dx, dy = args
                    if point != 'advance':
                        point = str(int(point))
                    glyph.setdefault('deltas', []).append([axis, int(position), point, int(dx), int(dy)])
                elif op == 'caret' and len(args) == 1:
                    glyph.setdefault('carets', []).append(int(args[0]))
                else:
                    raise ValueError(f'invalid glyph directive {op}')
            elif op in ('units', 'ascent', 'descent', 'weight', 'family') and len(args) == 1:
                target = defaults if face is None else face
                target[op] = args[0] if op == 'family' else int(args[0])
            elif face is None:
                if op != 'face' or len(args) != 1:
                    raise ValueError('expected face')
                face = {'weight': 400, 'family': args[0], **defaults}
                face.update(name=args[0], glyphs={}, kern=[], palettes={}, metadata={})
                faces.append(face)
            elif op == 'glyph' and args:
                glyph = dict(codes=[code(a) for a in args[1:]], path=[], layers=[], fill='nonzero')
                unique(face['glyphs'], args[0], glyph)
            elif op == 'palette' and len(args) == 1:
                palette = {}
                unique(face['palettes'], args[0], palette)
            elif op == 'meta':
                key, value = args
                unique(face['metadata'], key, value)
            elif op in ('kern', 'vkern'):
                left, right, adjust = args
                face.setdefault(op, []).append([left, right, int(adjust)])
            elif op == 'class' and len(args) >= 2:
                unique(face.setdefault('classes', {}), args[0], args[1:])
            elif op in ('sequence', 'ligature') and len(args) >= 4 and args[-2] == '->':
                sequence = args[:-2]
                if op == 'ligature':
                    sequence = [face['glyphs'][a]['codes'][0] for a in sequence]
                else:
                    sequence = list(map(code, sequence))
                face.setdefault('sequences', []).append([sequence, args[-1]])
            elif op == 'axis':
                name, lo, default, hi = args
                unique(face.setdefault('axes', {}), name, [int(lo), int(default), int(hi)])
            else:
                raise ValueError(f'invalid face directive {op}')
        except (ValueError, KeyError, IndexError) as error:
            raise ValueError(f'line {number}: {error}') from error
    if face is not None or not faces:
        raise ValueError('missing face or end')
    for face in faces:
        if not {'units', 'ascent', 'descent'} <= face.keys():
            raise ValueError(f'{face["name"]}: missing units, ascent or descent')
        for name, glyph in face['glyphs'].items():
            if 'advance' not in glyph:
                raise ValueError(f'{name}: missing advance')
        sort_dependencies(face)
    return faces


def dump(faces):
    lines = ['glyf 3']

    def put(level, *args):
        lines.append('\t' * level + shlex.join(list(map(str, args))))

    def unicode_token(value):
        return f'U+{value:04X}'

    for face in faces:
        put(0, 'face', face['name'])
        for key in ('family', 'units', 'ascent', 'descent', 'weight'):
            put(1, key, face[key])
        for key, value in face['metadata'].items():
            put(1, 'meta', key, value)
        for key, axis in face.get('axes', {}).items():
            put(1, 'axis', key, *axis)
        for key, colors in face['palettes'].items():
            put(1, 'palette', key)
            for name, value in colors.items():
                put(2, name, value)
            put(1, 'end')
        for name, glyph in face['glyphs'].items():
            put(1, 'glyph', name, *map(unicode_token, glyph['codes']))
            for key in ('advance', 'vertical', 'cells', 'fill'):
                if key in glyph and glyph[key] != 'nonzero':
                    put(2, key, glyph[key])
            for command in glyph['path']:
                put(2, *command)
            for child, x, y in glyph.get('components', []):
                put(2, 'use', child, 'at', x, y)
            for key in ('anchor', 'mark'):
                for label, position in glyph.get(key, {}).items():
                    put(2, key, label, *position)
            for key in ('layer', 'delta'):
                for item in glyph.get(key + 's', []):
                    put(2, key, *item)
            for caret in glyph.get('carets', []):
                put(2, 'caret', caret)
            put(1, 'end')
        for key, members in face.get('classes', {}).items():
            put(1, 'class', key, *members)
        for key in ('kern', 'vkern'):
            for pair in face.get(key, []):
                put(1, key, *pair)
        for sequence, name in face.get('sequences', []):
            put(1, 'sequence', *map(unicode_token, sequence), '->', name)
        put(0, 'end')
    return '\n'.join(lines) + '\n'


def dependencies(glyph):
    for key in ('components', 'layers'):
        for item in glyph.get(key, []):
            yield item[0]


def order(glyphs):
    # Stable topological order also makes a single-pass expansion budget possible.
    from graphlib import TopologicalSorter
    graph = {name: list(dependencies(g)) for name, g in glyphs.items()}
    for children in graph.values():
        for name in children:
            if name not in glyphs:
                raise ValueError(f'unknown glyph {name}')
    return list(TopologicalSorter(graph).static_order())


def sort_dependencies(face):
    glyphs = face['glyphs']
    seen = set()
    for name, glyph in glyphs.items():
        if any(child not in seen for child in dependencies(glyph)):
            face['glyphs'] = {key: glyphs[key] for key in order(glyphs)}
            break
        seen.add(name)


def subset(face, text):
    codes = set(map(ord, text))
    glyphs = face['glyphs']
    keep = {n for n, g in glyphs.items() if codes.intersection(g['codes']) or n == '.notdef'}
    face['sequences'] = [s for s in face.get('sequences', []) if codes.issuperset(s[0])]
    keep.update(s[1] for s in face['sequences'])
    for name in reversed(order(glyphs)):
        if name in keep:
            keep.update(dependencies(glyphs[name]))
    face['glyphs'] = {n: g for n, g in glyphs.items() if n in keep}
    classes = {k: [n for n in members if n in keep] for k, members in face.get('classes', {}).items()}
    face['classes'] = {k: v for k, v in classes.items() if v}
    keep.update('@' + k for k in face['classes'])
    for key in ('kern', 'vkern'):
        face[key] = [p for p in face.get(key, []) if p[0] in keep and p[1] in keep]


def bake(face, settings):
    axes = face.pop('axes', {})
    for name, value in settings.items():
        if name not in axes or not axes[name][0] <= value <= axes[name][2]:
            raise ValueError(f'invalid axis setting {name}={value}')
    for glyph in face['glyphs'].values():
        points = [(command, i) for command in glyph['path'] for i in range(1, len(command), 2)]
        tracks = {}
        for axis, position, point, dx, dy in glyph.pop('deltas', []):
            lo, default, hi = axes[axis]
            if not lo <= position <= hi or position == default:
                raise ValueError('invalid master position')
            if point != 'advance' and not 0 <= int(point) < len(points):
                raise ValueError('invalid point index')
            track = tracks.setdefault((axis, point), {default: (0, 0)})
            if position in track:
                raise ValueError('duplicate master')
            track[position] = (dx, dy)
        for (axis, point), track in tracks.items():
            value = settings.get(axis, axes[axis][1])
            a = max((x for x in track if x <= value), default=min(track))
            b = min((x for x in track if x >= value), default=max(track))
            dx, dy = [left if a == b else left + (right - left) * (value - a) // (b - a)
                      for left, right in zip(track[a], track[b])]
            if point == 'advance':
                glyph['advance'] += dx
                glyph['vertical'] = glyph.get('vertical', face['units']) + dy
            else:
                command, i = points[int(point)]
                command[i] += dx
                command[i + 1] += dy


def flatten(face, budget):
    if face.get('axes') or any(g.get('deltas') for g in face['glyphs'].values()):
        raise ValueError('bake axes before expanding components')
    glyphs = face['glyphs']
    for name in order(glyphs):
        glyph = glyphs[name]
        budget -= len(glyph['path'])
        if budget < 0:
            raise ValueError('geometry budget exceeded')
        for child, x, y in glyph.pop('components', []):
            path = glyphs[child]['path']
            budget -= len(path)
            if budget < 0:
                raise ValueError('geometry budget exceeded')
            for op, *coords in path:
                glyph['path'].append([op, *(p + (y if i % 2 else x) for i, p in enumerate(coords))])
