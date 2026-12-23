"""Position glyphs in design units; clusters refer to the original UTF-8 bytes."""
from .pack import CLASS, kerning


def shape(face, text, vertical=False):
    glyphs = face['glyphs']
    ids = {name: i for i, name in enumerate(glyphs, 1)}
    mapping = {cp: name for name, glyph in glyphs.items() for cp in glyph['codes']}
    sides, pairs = kerning(face)
    adjustments = pairs['vkern' if vertical else 'kern']
    root = {}
    for sequence, name in face.get('sequences', []):
        node = root
        for cp in sequence:
            node = node.setdefault(cp, {})
        node[None] = name
    result = []
    origin = pos = offset = 0
    base = None
    while pos < len(text):
        cp = ord(text[pos])
        name = mapping.get(cp)
        end = pos + 1
        node = root
        for i in range(pos, len(text)):
            node = node.get(ord(text[i]))
            if node is None:
                break
            if None in node:
                name, end = node[None], i + 1
        if name is None:
            raise ValueError(f'unmapped U+{cp:04X} at byte {offset}')
        glyph = glyphs[name]
        length = len(text[pos:end].encode())
        mark = glyph.get('mark', {})
        attached = False
        if base is not None and mark:
            for parent in (result[-1], base):
                anchors = glyphs[parent['glyph']].get('anchor', {})
                common = mark.keys() & anchors.keys()
                if common:
                    key = min(common)
                    x = parent['x'] + anchors[key][0] - mark[key][0]
                    y = parent['y'] + anchors[key][1] - mark[key][1]
                    attached = True
                    break
        if not attached:
            if base is not None:
                left = base['glyph']
                classes = CLASS + sides[0].get(left, 0), CLASS + sides[1].get(name, 0)
                delta = adjustments.get((ids[left], ids[name]), adjustments.get(classes, 0))
                base['advance'] += delta
                origin += delta
            x, y = (0, -origin) if vertical else (origin, 0)
            advance = glyph.get('vertical', face['units']) if vertical else glyph['advance']
        else:
            advance = 0
        item = dict(glyph=name, x=x, y=y, advance=advance, cluster_start=offset, cluster_length=length)
        result.append(item)
        if not attached:
            base = item
        origin += advance
        offset += length
        pos = end
    return result
