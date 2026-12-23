"""Optional, offline-only TrueType and CFF outline conversion."""
import sys

from .source import sort_dependencies


def load(path):
    try:
        from fontTools.pens.basePen import BasePen
        from fontTools.ttLib import TTFont, TTLibError
    except ImportError as error:
        raise ValueError('TTF/OTF import requires fontTools') from error

    class Outline(BasePen):
        # BasePen handles transformed components and implied quadratic points.
        def __init__(self, glyphs):
            super().__init__(glyphs)
            self.path = []

        def _add(self, op, *points):
            self.path.append([op, *(round(value) for point in points for value in point)])

        def _moveTo(self, point):
            self._add('move', point)

        def _lineTo(self, point):
            self._add('line', point)

        def _curveToOne(self, a, b, c):
            self._add('cubic', a, b, c)

        def _qCurveToOne(self, a, b):
            self._add('quad', a, b)

        def _closePath(self):
            self._add('close')

        def _endPath(self):
            self._add('open')

    try:
        with TTFont(path) as font:
            names = font['name']
            metadata = {}
            for key, index in [('copyright', 0), ('version', 5), ('license', 13), ('license-url', 14)]:
                value = names.getDebugName(index)
                if value:
                    metadata[key] = ' '.join(value.splitlines())
            face = dict(name=names.getDebugName(2) or 'Regular', family=names.getDebugName(1) or path.stem,
                        units=font['head'].unitsPerEm, ascent=font['hhea'].ascent, descent=-font['hhea'].descent,
                        weight=font['OS/2'].usWeightClass if 'OS/2' in font else 400,
                        glyphs={}, kern=[], palettes={}, metadata=metadata)
            glyphs = font.getGlyphSet()
            for name in font.getGlyphOrder():
                pen = Outline(glyphs)
                glyphs[name].draw(pen)
                glyph = dict(advance=font['hmtx'][name][0], codes=[], path=pen.path, layers=[], fill='nonzero')
                if 'vmtx' in font:
                    glyph['vertical'] = font['vmtx'][name][0]
                face['glyphs'][name] = glyph
            for cp, name in (font.getBestCmap() or {}).items():
                face['glyphs'][name]['codes'].append(cp)
            if 'kern' in font:
                for table in font['kern'].kernTables:
                    if table.format != 0 or table.coverage != 1:
                        print('glyf: omitted unsupported kern subtable', file=sys.stderr)
                        continue
                    face['kern'].extend([a, b, value] for (a, b), value in sorted(table.kernTable.items()) if value)
            if 'CPAL' in font:
                for index, colors in enumerate(font['CPAL'].palettes):
                    face['palettes'][f'palette{index}' if index else 'default'] = {
                        f'c{i}': f'#{c.red:02x}{c.green:02x}{c.blue:02x}{c.alpha:02x}' for i, c in enumerate(colors)}
            if 'COLR' in font and font['COLR'].version == 0:
                for name, layers in font['COLR'].ColorLayers.items():
                    face['glyphs'][name]['layers'] = [
                        [layer.name, 'current' if layer.colorID == 65535 else f'c{layer.colorID}', 0, 0, 255]
                        for layer in layers]
            elif 'COLR' in font:
                print('glyf: omitted COLR v1 paint graph', file=sys.stderr)
            for tag in ('GPOS', 'GSUB', 'GDEF', 'fvar', 'gvar', 'MATH', 'SVG ', 'CBDT', 'sbix', 'fpgm', 'prep'):
                if tag in font:
                    print(f'glyf: omitted {tag}', file=sys.stderr)
            sort_dependencies(face)
            return [face]
    except TTLibError as error:
        raise ValueError(f'invalid SFNT: {error}') from error
