"""Author, inspect and render declarative GLYF fonts."""
import argparse
import json
from pathlib import Path
import struct
import sys

from . import layout, legacy, pack, render, sfnt, source, vex


def positive(value):
    number = int(value)
    if number <= 0:
        raise argparse.ArgumentTypeError('expected a positive integer')
    return number


def read(path, budget):
    with path.open('rb') as stream:
        signature = stream.read(6)
        stream.seek(0)
        if signature == b'GLYF\x03\x00':
            return pack.decode(stream, budget)
        if signature == b'GLYF\x02\x00':
            faces = legacy.load(path)
        elif path.suffix.lower() in ('.vex', '.svg'):
            faces = vex.load(path)
        elif signature[:4] in (b'OTTO', b'\x00\x01\x00\x00', b'true'):
            faces = sfnt.load(path)
        else:
            faces = source.parse(stream.read().decode())
    for face in faces:
        list(pack.sections(face))
    return faces


def inspect(path):
    with path.open('rb') as stream:
        count, entries = pack.directory(stream)
        result = [dict(sections={}) for _ in range(count)]
        for (index, tag), entry in entries.items():
            face = result[index]
            face['sections'][tag.decode('ascii')] = dict(offset=entry[0], length=entry[1], crc32c=entry[2])
            if tag == b'INFO':
                fields = ('units', 'ascent', 'descent', 'weight', 'max_expansion')
                face.update(zip(fields, struct.unpack('<IIIIQ', pack.read_chunk(stream, entry))))
            if tag == b'META':
                meta = pack.metadata(pack.read_chunk(stream, entry))
                face.update(family=meta['family'], name=meta['name'], metadata=meta['metadata'],
                            glyphs=len(meta['names']), axes=meta['axes'], palettes=list(meta['palettes']))
        return result


def output(args, data):
    if args.output is None:
        sys.stdout.buffer.write(data)
    else:
        args.output.write_bytes(data)


def run(args):
    op = args.command
    if op == 'inspect':
        print(json.dumps(inspect(args.input), indent=2, ensure_ascii=False))
        return
    faces = read(args.input, args.budget)
    if op == 'check':
        print(f'{args.input}: {len(faces)} faces, {sum(len(f["glyphs"]) for f in faces)} glyphs')
        return
    if op == 'compare':
        other = read(args.other, args.budget)
        if pack.encode(faces) != pack.encode(other):
            raise ValueError('font data differs')
        return
    if op in ('dump', 'import'):
        output(args, source.dump(faces).encode())
        return
    if op == 'subset':
        text = args.text_file.read_text(encoding='utf8') if args.text_file else args.text
        for face in faces:
            source.subset(face, text)
        faces = [face for face in faces if face['glyphs']]
    if op in ('build', 'optimize', 'subset'):
        if args.axis or args.flatten:
            for face in faces:
                source.bake(face, dict(args.axis))
                if args.flatten:
                    source.flatten(face, args.budget)
        if op == 'optimize':
            for face in faces:
                for key in ('kern', 'vkern'):
                    face[key] = [p for p in face.get(key, []) if p[2] or not p[0].startswith('@')]
        output(args, pack.encode(faces))
        return
    if not 0 <= args.face < len(faces):
        raise ValueError('face out of range')
    face = faces[args.face]
    source.bake(face, dict(args.axis))
    if op == 'shape':
        output(args, (json.dumps(layout.shape(face, args.text, args.vertical), indent=2) + '\n').encode())
        return
    source.flatten(face, args.budget)
    if op == 'export':
        output(args, vex.export_vex(face, args.glyph, args.palette).encode())
    elif op == 'atlas':
        data, meta = render.atlas(face, args.ppem, args.format, args.distance, args.padding, args.width,
                                  args.palette, args.foreground, args.pixels)
        if args.packed:
            output(args, render.pack_atlas(data, meta))
        else:
            output(args, data)
            Path(str(args.output) + '.json').write_text(json.dumps(meta, indent=2) + '\n', encoding='utf8')
    else:
        if op == 'specimen':
            run = []
            step = face['units'] * 3 // 2
            for i, name in enumerate(face['glyphs']):
                row, col = divmod(i, args.columns)
                run.append(dict(glyph=name, x=col*step, y=-row*step, advance=0))
        else:
            run = layout.shape(face, args.text, args.vertical)
        output(args, render.render(face, run, args.ppem, args.palette, args.foreground, args.pixels))


def axis(value):
    name, position = value.split('=', 1)
    return name, int(position)


def main():
    parser = argparse.ArgumentParser(prog='glyf', description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    for op in ('build', 'check', 'inspect', 'dump', 'import', 'compare', 'subset', 'optimize',
               'shape', 'render', 'specimen', 'atlas', 'export'):
        cmd = commands.add_parser(op)
        cmd.add_argument('input', type=Path)
        cmd.add_argument('--budget', type=positive, default=1_000_000, help='expanded path commands or sequence scalars')
        if op not in ('check', 'inspect', 'compare'):
            cmd.add_argument('-o', '--output', type=Path, required=op == 'atlas')
            if op not in ('dump', 'import'):
                cmd.add_argument('--axis', type=axis, action='append', default=[], metavar='NAME=VALUE')
        if op in ('build', 'optimize', 'subset'):
            cmd.add_argument('--flatten', action='store_true', help='bake axes and expand outline components')
        if op == 'compare':
            cmd.add_argument('other', type=Path)
        if op == 'subset':
            group = cmd.add_mutually_exclusive_group(required=True)
            group.add_argument('--text-file', type=Path)
            group.add_argument('--text')
        if op in ('shape', 'render', 'specimen', 'atlas', 'export'):
            cmd.add_argument('--face', type=int, default=0)
        if op in ('shape', 'render'):
            cmd.add_argument('text')
            cmd.add_argument('--vertical', action='store_true')
        if op in ('render', 'specimen', 'atlas', 'export'):
            cmd.add_argument('--palette')
        if op in ('render', 'specimen', 'atlas'):
            cmd.add_argument('--foreground', default='#000000')
            cmd.add_argument('--ppem', type=positive, default=48)
            cmd.add_argument('--pixels', type=positive, default=16_777_216)
        if op == 'specimen':
            cmd.add_argument('--columns', type=positive, default=16)
        if op == 'atlas':
            cmd.add_argument('--format', choices=render.BITS, default='mtsdf')
            cmd.add_argument('--packed', action='store_true', help='write a native GLYA texture page')
            cmd.add_argument('--width', type=positive, default=1024)
            cmd.add_argument('--distance', type=positive, default=4)
            cmd.add_argument('--padding', type=positive, default=5)
        if op == 'export':
            cmd.add_argument('--glyph', required=True)
            cmd.add_argument('--format', choices=['vex'], default='vex')
    args = parser.parse_args()
    try:
        run(args)
    except (ValueError, KeyError, IndexError, TypeError, OverflowError, struct.error, OSError) as error:
        parser.exit(1, f'glyf: {args.input}: {error}\n')


if __name__ == '__main__':
    main()
