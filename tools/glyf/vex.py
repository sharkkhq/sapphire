"""Static VEX v1 interchange for GLYF 3 glyphs."""
import sys
from xml.etree.ElementTree import ParseError

from .source import ARITY, COLOR


def load(path):
    from tools.svg_to_vex import convert_svg_file, rect_to_path_ops, validate_vex

    if path.suffix.lower() == '.svg':
        try:
            text, warnings, info = convert_svg_file(path)
        except ParseError as error:
            raise ValueError(f'invalid SVG: {error}') from error
        for warning in warnings:
            print(f'glyf: {warning}', file=sys.stderr)
    else:
        text = path.read_text(encoding='utf8')
        info = validate_vex(text)
    width, height = round(info.canvas_w), round(info.canvas_h)
    if width <= 0 or height <= 0:
        raise ValueError('empty vector canvas')
    glyphs = {}
    layers = []
    ink, fill, opacity = '#000000', 'nonzero', 255
    states = []
    lines = iter(line.split('//', 1)[0].split() for line in text.splitlines())
    for tokens in lines:
        if not tokens:
            continue
        op, *args = tokens
        if op in ('vex', 'canvas') or tokens == ['stroke', 'none']:
            continue
        if op == 'push':
            states.append((ink, fill, opacity))
        elif op == 'pop':
            ink, fill, opacity = states.pop()
        elif op == 'fill' and (COLOR.fullmatch(args[0]) or args[0] == 'current'):
            ink = args[0]
        elif op == 'winding':
            fill = args[0]
        elif op == 'opacity':
            opacity = round(float(args[0]) * 255)
        elif op in ('path', 'rect'):
            if op == 'rect':
                commands = rect_to_path_ops(*map(float, args))
            else:
                commands = []
                for command in lines:
                    if command == ['end']:
                        break
                    if command:
                        commands.append(command)
            outline = []
            for kind, *values in commands:
                if kind not in ARITY or len(values) != ARITY[kind]:
                    raise ValueError(f'unsupported VEX path command {kind}')
                if kind == 'move' and outline and outline[-1][0] != 'close':
                    outline.append(['close'])
                coords = [round(float(v)) for v in values]
                outline.append([kind, *(height - v if i % 2 else v for i, v in enumerate(coords))])
            if outline and outline[-1][0] != 'close':
                outline.append(['close'])
            name = f'part{len(layers)}'
            glyphs[name] = dict(advance=width, codes=[], path=outline, fill=fill, layers=[])
            layers.append([name, ink, 0, 0, opacity])
        else:
            raise ValueError(f'unsupported static VEX directive: {op}')
    if not layers:
        raise ValueError('no visible vector paths')
    glyphs['icon'] = dict(advance=width, codes=[0xe000], path=[], fill='nonzero', layers=layers)
    return [dict(family=path.stem, name='regular', units=height, ascent=height, descent=0,
                 weight=400, glyphs=glyphs, kern=[], metadata={}, palettes={})]


def _resolve_paint(face, ink, palette):
    if ink == 'current' or COLOR.fullmatch(ink):
        return ink
    palettes = face.get('palettes', {})
    if palette is not None:
        if palette not in palettes:
            raise ValueError(f'unknown palette {palette}')
        table = palettes[palette]
    elif palettes:
        table = palettes.get('default', palettes[min(palettes)])
    else:
        raise ValueError(f'unknown color {ink}')
    if ink not in table or not COLOR.fullmatch(table[ink]):
        raise ValueError(f'unknown color {ink}')
    return table[ink]


def _format_opacity(opacity):
    if not isinstance(opacity, int) or not 0 <= opacity <= 255:
        raise ValueError(f'invalid opacity {opacity}')
    if opacity == 0:
        return '0'
    if opacity == 255:
        return '1'
    return f'{opacity / 255:.6f}'.rstrip('0').rstrip('.')


def _emit_path(lines, path, ascent, dx, dy):
    if not path:
        return
    commands = []
    active = False
    for op, *coords in path:
        if op not in ARITY or len(coords) != ARITY[op] or (op == 'move') == active:
            raise ValueError(f'invalid contour at {op}')
        active = op not in ('close', 'open')
        if op == 'open':
            continue
        if op == 'close':
            commands.append('\tclose')
        else:
            transformed = [
                str(ascent - (coord + dy)) if i % 2 else str(coord + dx)
                for i, coord in enumerate(coords)
            ]
            commands.append(f'\t{op} ' + ' '.join(transformed))
    if active:
        raise ValueError('unterminated contour')
    if commands:
        lines.append('path')
        lines.extend(commands)
        lines.append('end')


def export_vex(face, glyph_name, palette=None) -> str:
    glyphs = face['glyphs']
    if glyph_name not in glyphs:
        raise KeyError(glyph_name)
    glyph = glyphs[glyph_name]
    if glyph.get('components'):
        raise ValueError(f'glyph {glyph_name!r} has unflattened components')

    units = face['units']
    ascent = face['ascent']
    descent = face['descent']
    width = glyph.get('advance', 0)
    if width <= 0:
        width = units
    height = ascent + descent
    if height <= 0:
        height = units
    if not (0 < width <= 65536 and 0 < height <= 65536):
        raise ValueError(f'invalid canvas dimensions {width}x{height}')

    lines = ['vex 1', f'canvas {width} {height}']
    cur_fill = None
    cur_opacity = 255
    cur_winding = 'nonzero'

    def draw(target, ink, dx, dy, opacity):
        nonlocal cur_fill, cur_opacity, cur_winding
        path = target.get('path', [])
        if not path:
            return
        paint = _resolve_paint(face, ink, palette)
        opacity_str = _format_opacity(opacity)
        winding = target.get('fill', 'nonzero')
        if winding not in ('nonzero', 'evenodd'):
            raise ValueError(f'invalid fill rule {winding}')
        if paint != cur_fill:
            lines.append(f'fill {paint}')
            cur_fill = paint
        if opacity != cur_opacity:
            lines.append(f'opacity {opacity_str}')
            cur_opacity = opacity
        if winding != cur_winding:
            lines.append(f'winding {winding}')
            cur_winding = winding
        _emit_path(lines, path, ascent, dx, dy)

    if not glyph.get('layers'):
        draw(glyph, 'current', 0, 0, 255)
    for child_name, ink, dx, dy, opacity in glyph.get('layers', []):
        if child_name not in glyphs:
            raise ValueError(f'unknown layer glyph {child_name}')
        child = glyphs[child_name]
        if child.get('components'):
            raise ValueError(f'layer glyph {child_name!r} has unflattened components')
        if child.get('layers'):
            raise ValueError(f'nested layers in {child_name!r}')
        draw(child, ink, dx, dy, opacity)

    return '\n'.join(lines) + '\n'
