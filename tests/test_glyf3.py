import io
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from tools.glyf import layout, legacy, pack, render, source, vex
from tools.glyf.distance import field


class GLYF(unittest.TestCase):
    def setUp(self):
        self.face, = source.parse(Path('examples/glyf/signal.glyft').read_text())

    def test_v2_roundtrip(self):
        path = Path('std/font/fonts.glyf')
        faces = legacy.load(path)
        binary = pack.encode(faces)
        self.assertLess(len(binary), path.stat().st_size)
        decoded = pack.decode(io.BytesIO(binary))
        self.assertEqual(len(decoded), 5)
        self.assertEqual(sum(len(f['kern']) for f in decoded), 4179)
        for old, new in zip(faces, decoded, strict=True):
            self.assertEqual(layout.shape(old, 'AVATAR café'), layout.shape(new, 'AVATAR café'))
            self.assertEqual(old['glyphs'], new['glyphs'])
        self.assertEqual(pack.encode(source.parse(source.dump(decoded))), binary)

    def test_attachments_and_subset(self):
        face = self.face
        run = layout.shape(face, 'A\u0307V')
        self.assertEqual([(p['x'], p['y'], p['advance']) for p in run], [(0, 0, 620), (350, 720, 0), (620, 0, 700)])
        source.subset(face, '\ue001VV')
        source.bake(face, {'weight': 550})
        source.flatten(face, 100)
        self.assertEqual(set(face['glyphs']), {'alert', 'A', 'dot', 'V', 'doubleV'})
        self.assertEqual(face['glyphs']['A']['path'][0], ['move', 12, 0])
        self.assertIn('fill #FEBF48', vex.export_vex(face, 'alert', 'dark'))
        self.assertEqual(layout.shape(face, 'VV')[0]['glyph'], 'doubleV')

    def test_reject_inconsistent_tables(self):
        data = bytearray(pack.encode([self.face]))
        count, entries = pack.directory(io.BytesIO(data))
        self.assertEqual(count, 1)
        with self.assertRaisesRegex(ValueError, 'sequence expansion'):
            pack.decode(io.BytesIO(data), budget=1)
        with self.assertRaises(ValueError):
            pack.decode(io.BytesIO(data[:-1]))
        start, length, _ = entries[0, b'KCLS']
        data[start + 2] = 1
        with self.assertRaisesRegex(ValueError, 'bad section'):
            pack.decode(io.BytesIO(data))
        with self.assertRaisesRegex(ValueError, 'sparse'):
            list(pack.sparse_pairs(data[start:start+length]))
        self.face['glyphs']['V']['components'] = [['doubleV', 0, 0]]
        with self.assertRaises(ValueError):
            pack.encode([self.face])

    def test_geometry_and_masters(self):
        path = [['move', -32768, 32767], ['cubic', 32767, -32768, 5, -1, -20, 0], ['close']]
        self.assertEqual(pack.decode_path(pack.encode_path(path)), path)
        with self.assertRaisesRegex(ValueError, 'bake'):
            source.flatten(self.face, 100)
        text = source.dump([self.face]).replace('delta weight 700 0 -25 0', 'delta weight 700 0 -25 0\ndelta weight 700 00 2 0')
        with self.assertRaisesRegex(ValueError, 'duplicate master'):
            pack.encode(source.parse(text))
        source.bake(self.face, {})
        with self.assertRaisesRegex(ValueError, 'geometry budget'):
            source.flatten(self.face, 10)

    def test_static_vector_interchange(self):
        with TemporaryDirectory() as directory:
            icon = Path(directory) / 'alert.vex'
            icon.write_text(vex.export_vex(self.face, 'alert'))
            face, = vex.load(icon)
            self.assertEqual(face['glyphs']['icon']['layers'][1][1], '#FF6040')
            svg = Path(directory) / 'square.svg'
            svg.write_text('<svg width="24" height="24"><rect width="8" height="5"/></svg>')
            face, = vex.load(svg)
            self.assertEqual(face['glyphs']['part0']['path'][2], ['line', 8, 19])

    def test_distance_channels(self):
        square = [[(1, 1), (5, 1), (5, 5), (1, 5)]]
        sdf = field(square, 6, 6, 'sdf', 2)
        multi = field(square, 6, 6, 'mtsdf', 2)
        self.assertEqual(multi[3::4], sdf)
        self.assertEqual(bytes(v for i, v in enumerate(multi) if i % 4 != 3), field(square, 6, 6, 'msdf', 2))
        self.assertGreater(max(multi[4:7]), 128)
        self.assertLess(sorted(multi[4:7])[1], 128)
        self.assertLess(sdf[0], sdf[1])
        self.assertGreater(sdf[7], 128)
        hole = square + [[(2, 2), (4, 2), (4, 4), (2, 4)]]
        self.assertLess(field(hole, 6, 6, 'sdf', 2, True)[14], 128)
        self.assertGreater(field(hole, 6, 6, 'sdf', 2)[14], 128)

    def test_atlas_layout(self):
        source.bake(self.face, {})
        source.flatten(self.face, 100)
        for kind, bits in render.BITS.items():
            page, meta = render.atlas(self.face, 12, kind, 2, 2, 37, 'default', '#ffffff', 10000)
            self.assertEqual(len(page), ((37 * bits + 7) // 8) * meta['height'])
            self.assertTrue(any(page))
            if kind == 'rgba':
                self.assertIn(bytes.fromhex('ff6040'), page)
        with self.assertRaisesRegex(ValueError, 'pixel budget'):
            render.atlas(self.face, 12, 'a1', 2, 2, 37, 'default', '#ffffff', 1)
