#!/usr/bin/env bash
# Default: generate and build only. Use --run on a Linux x86-64 AMD RDNA host.
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 - "$ROOT" "$@" <<'PY'
import argparse
import itertools
import math
import os
import platform
import statistics
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(sys.argv.pop(1))
parser = argparse.ArgumentParser(prog='tests/bench_bifrost_amd_mrt.sh', allow_abbrev=False,
    description='Build four-MRT variants offline; only --run executes GPU work.')
parser.add_argument('--run', action='store_true', help='time record + clear + draw + submit + fence wait')
suite = parser.add_mutually_exclusive_group()
suite.add_argument('--color-ops', action='store_true',
    help='compare all 16 logic operations, opaque, preset and custom blends across all four targets')
suite.add_argument('--equations', action='store_true',
    help='compare additive with MIN/MAX/SUBTRACT/REVERSE_SUBTRACT on MRT1-3 (exact RGBA8)')
suite.add_argument('--slot-blend', action='store_true',
    help='compare shared custom additive, independent additive, mixed per-slot custom and constant factors')
suite.add_argument('--raster', action='store_true',
    help='compare filled quads and one- and seven-pixel triangle outlines')
parser.add_argument('--memory', choices=('readback', 'mapped-gpu'), default='readback')
parser.add_argument('--power', choices=('low', 'high'), default='high')
parser.add_argument('--instances', type=int, default=1, help='overlapping instances per --raster draw')
parser.add_argument('--warmup', type=int, default=10, help='untimed frames per batch (default 10)')
parser.add_argument('--iterations', type=int, default=100, help='timed frames per batch (default 100)')
parser.add_argument('--rounds', type=int, help='batches per variant (default 3; 10 for --raster, 10 for --equations, 20 for --color-ops and --slot-blend)')
args = parser.parse_args()
if args.rounds is None:
    args.rounds = (20 if args.color_ops or args.slot_blend else
                   10 if args.equations else 10 if args.raster else 3)
exact = args.equations or args.color_ops or args.slot_blend or args.raster
if not 1 <= args.instances < 1 << 32 or (not args.raster and args.instances != 1):
    parser.error('--instances requires --raster and a positive u32')
if args.warmup < 0 or args.iterations < 1 or args.rounds < 1:
    parser.error('warmup must be nonnegative; iterations and rounds must be positive')
if args.warmup + args.iterations >= 1 << 64:
    parser.error('frame count must fit a u64')
if args.run and (platform.system(), platform.machine()) != ('Linux', 'x86_64'):
    parser.error('--run requires Linux x86-64')

fixture = root / 'tests/test_bifrost_amd_arb_width.sh'
source = fixture.read_text()

# Never source or run the fixture. Reject stale or ambiguous splice points.
def splice(start, stop, replacement=''):
    global source
    for marker in (start, stop):
        if source.count(marker) != 1:
            sys.exit(f'{fixture}: expected one occurrence of {marker!r}')
    left = source.index(start)
    right = source.index(stop)
    if left >= right:
        sys.exit(f'{fixture}: {start!r} must precede {stop!r}')
    source = source[:left] + replacement + source[right:]


def replace(old, new, count=1):
    global source
    if source.count(old) != count:
        sys.exit(f'{fixture}: expected {count} occurrences of {old!r}')
    source = source.replace(old, new)


header = '''cat > "$TMP/live_arb_amd.asm" <<'EOF'\n'''
if source.count(header) != 1 or '\nEOF\n' not in source.split(header)[1]:
    sys.exit(f'{fixture}: missing live assembly heredoc')
source = source.split(header)[1].split('\nEOF\n')[0] + '\n'
replace('bt.Power.HIGH', 'bt.Power.' + args.power.upper())
splice('W_SM  =', 'shader vertex arb_vs')
splice('// Single-RT green FS', 'shader fragment arb_fs_mrt')
replace('\tuniform pick_id @ 0\n', '')
replace('mrt 1, r32u', 'mrt 1, rgba')
# Overlap red and alpha so MAX differs from addition; green reverses the operand order.
secondary = [0.75, 0.25, 0.0, 0.75] if exact else [0.0, 0.5, 0.0, 0.5]
splice('\tv4 = pick_id', '\tend_shader\nend\n\norg', ''.join(
    f'\tv{i} = {value}\n' for i, value in enumerate(secondary * 3, 4)))
replace('bt.Format.R32U', 'bt.Format.RGBA8', 2)
splice('verts_far_red:', 'align 4\n_start:')
if args.raster:
    splice('verts_near_green:', 'align 4\n_start:', 'verts_near_green:\nRASTER_VERTICES\n')
    replace('movi @a2, verts_end - verts_near_green', 'a2 = RASTER_BYTES')
    # Equal against the exact expected depth distinguishes clamp from clip disable alone.
    replace('t0 = bt.Compare.LESS', 't0 = bt.Compare.EQUAL')
    replace('movi @t0:32, 0x3f800000\n\t\t\tmem32[stack + frame.pass + bt.Pass.clear_depth]',
            'movi @t0:32, RASTER_DEPTH\n\t\t\tmem32[stack + frame.pass + bt.Pass.clear_depth]')
    replace('addr_stack @a2, frame.pipe_mrt', '''movi @t0:32, RASTER_TOPOLOGY
			mem32[stack + frame.gdesc + bt.GfxDesc.topology] = t0:32
			addr_stack @a2, frame.pipe_mrt''')
else:
    replace('movi @a2, verts_end - verts_near_green', 'a2 = 96')
if args.color_ops or args.slot_blend:
    caps = 'bt.CAP_CUSTOM_BLEND | bt.CAP_SLOT_BLEND' if args.slot_blend else 'bt.CAP_CUSTOM_BLEND | bt.CAP_LOGIC'
    replace('t0:32 &= bt.CAP_BLEND_EQUATIONS\n\t\t\tif t0:32 == 0 then', f'''movi @t1:32, {caps}
			t0:32 &= t1:32
			if t0:32 ~= t1:32 then''')
elif args.raster:
    replace('t0:32 &= bt.CAP_BLEND_EQUATIONS', 't0:32 &= bt.CAP_RASTER_MODES')
elif not args.equations:
    splice('t0:32 &= bt.CAP_BLEND_EQUATIONS', '// Allocate slab for IB')
splice('rt_sm: bt.Texture,', 'tdesc: bt.TextureDesc')
splice('pipe_masked: bt.Handle,', 'cmd: bt.Cmd')
replace('push_val: u32[4]', 'result: u64[4]')
splice('movi @t0, bt.GfxFlags.NO_BLUE', 'addr_stack @a0, frame.tdesc')
if args.slot_blend:
    replace('import "std/bifrost/types.asm" as bt',
            'import "std/bifrost/types.asm" as bt\nSLOT_UNIT = bt.FACTOR_ONE | (bt.FACTOR_ONE << bt.DEST_FACTOR_SHIFT)')
    replace('gdesc: bt.GfxDesc', 'gdesc: bt.GfxBlendDesc')
    replace('movi @a1, bt.GfxDesc.SIZE', 'movi @a1, bt.GfxBlendDesc.SIZE')
slot_setup = '\nSLOT_SETUP' if args.slot_blend else ''
replace('addr_stack @a2, frame.pipe_mrt', f'''addr_stack @a2, frame.pipe_mrt
			movi @t0:32, BLEND_WORD
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
			movi @t0:32, COLOR_FLAGS
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32{slot_setup}''')
splice('\t\t\t// ---- CASE B:', '\t\t\taddr_stack @a0, frame.dev\n\t\t\taddr_stack @a1, frame.cmd', f'''			t0:32 = mem32[stack + frame.caps + bt.Caps.device_id]
			mem32[stack + frame.result + 24] = t0:32
			movi @p0, {args.warmup + args.iterations}
			.next_frame:
			movi @t0, {args.iterations}
			if p0 == t0 then
				invoke ostime.clock_monotonic_ns
				p1 := r0
			end
''')
if args.memory == 'mapped-gpu':
    replace('t0 = bt.Mem.READBACK', 't0 = bt.Mem.GPU | bt.Mem.UPLOAD')
clear = {'r': 0.25, 'g': 1.0, 'a': 0.25} if exact else {'r': 1.0}
clear_lines = []
for channel, value in clear.items():
    bits, = struct.unpack('<I', struct.pack('<f', value))
    clear_lines.append(f'movi @t0:32, {bits:#x}')
    for slot in range(1, 4):
        clear_lines.append(f'mem32[stack + frame.pass + bt.Pass.color + {slot * 32} + bt.Attach.clear_{channel}] = t0:32')
replace('movi @t0:32, 0xCAFE0001\n\t\t\tmem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.clear_r] = t0:32',
        '\n\t\t\t'.join(clear_lines))
splice('// Clear all four colors without a draw.', '// Depth D32F clear')
splice('// Pass B:', 'addr_stack @a0, frame.cmd\n\t\t\tinvoke bf.finish')
splice('// Draw 2:', 'addr_stack @a0, frame.cmd\n\t\t\tinvoke bf.end_pass\n\t\t\tif r0 ~= bt.Status.OK then\n\t\t\t\terr = 34')
splice('// Draw 1:', 'addr_stack @a0, frame.dr')
splice('t0 = mem64[stack + frame.pipe_masked]', 't0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]')
splice('addr_stack @t0, frame.push_val', 't0 = mem64[stack + frame.pipe_mrt]')
if args.raster:
    replace('t0 = 3\n\t\t\tmem32[stack + frame.dr + bt.Draw.count]',
            f'''t0 = RASTER_COUNT
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			movi @t0:32, {args.instances}
			mem32[stack + frame.dr + bt.Draw.instances]''')


def readback(edges=False, wide=False):
    covered = [(0, 0), (425, 525), (849, 1049)]
    clear = []
    if args.raster:
        covered = [(700, 150), (150, 900), (425, 525)]
    if edges:
        # Check all three edges, including the diagonal skipped by a line-list fallback.
        covered = [(416, 535), (212, 525), (425, 262)]
        radius = 3 if wide else 0
        if wide:
            covered += [(209, 525), (215, 525), (425, 259), (425, 265)]
        clear = [(320, 400), (211 - radius, 525), (213 + radius, 525)]
    checks = []
    for i, target in enumerate(('rt_col', 'rt_mrt1', 'rt_mrt2', 'rt_mrt3')):
        checks.append(f'''			t0 = mem64[stack + frame.{target} + bt.Texture.cpu_va]
			if t0 == 0 then
				err = 81
				goto .fail
			end''')
        for j, (x, y) in enumerate(covered + clear):
            checks.append(f'\t\t\tmovi @a0, {y} * P_BIG + {x} * 4')
            if not j:
                checks.append('\t\t\tt1:32 = mem32[t0 + a0]')
                continue
            if j == len(covered):
                checks.append('\t\t\tmovi @a2:32, ' + ('0x4000ff40' if i else '0xff0000ff'))
            expected = 't1' if j < len(covered) else 'a2'
            checks.append(f'''			a1:32 = mem32[t0 + a0]
			if a1:32 ~= {expected}:32 then
				err = {81 + j}
				goto .fail
			end''')
        checks.append(f'\t\t\tmem32[stack + frame.result + {8 + 4*i}] = t1:32')
    return '\n'.join(checks)


splice('\t\t\t// ---- Verify Case A', '\t\t\t.fail:', '''			p0 -= 1
			if p0 ~= 0 then
				goto .next_frame
			end
			invoke ostime.clock_monotonic_ns
			r0 -= p1
			mem64[stack + frame.result] = r0
READBACK_CHECKS
			addr_stack @a0, frame.dev
			invoke bf.close
			a0 = 1
			addr_stack @a1, frame.result
			a2 = 28
			invoke osio.write
			a0 = 0
			invoke osproc.exit

''')
splice('msg_live_ok:', 'align 16\nk_vs:')
splice('k_fs_green:', 'k_fs_mrt:')
splice('k_fs_blend:', 'emit smem.text')
replace('emit osio.text', 'emit osio.text\nemit ostime.text')
source = '\n'.join(line for line in source.splitlines() if not line.lstrip().startswith('//')) + '\n'
if source.count('invoke bf.draw') != 1 or source.count('invoke bf.wait') != 1:
    sys.exit(f'{fixture}: expected one draw and one wait per frame')

variants = {'opaque': ['OPAQUE'] * 3, 'mixed': ['ALPHA', 'PREMUL', 'ADDITIVE'],
            'additive': ['ADDITIVE'] * 3}
expected = {'OPAQUE': (0, 128, 0, 128), 'ALPHA': (128, 64, 0, 128),
            'PREMUL': (128, 128, 0, 128), 'ADDITIVE': (255, 128, 0, 128)}
if args.equations:
    # RGBA8 source (191,64,0,191) over destination (64,255,0,64).
    expected = {'ADDITIVE': (255, 255, 0, 255), 'MIN': (64, 64, 0, 64),
                'MAX': (191, 255, 0, 191), 'SUBTRACT': (127, 0, 0, 127),
                'REVERSE_SUBTRACT': (0, 191, 0, 0)}
    variants = {mode.lower(): [mode] * 3 for mode in expected}


def blend_flags(modes):
    if args.equations and modes[0] != 'ADDITIVE':
        # Select all secondary equations but leave MRT0 opaque.
        fields = ['(bt.GFX_EQUATION_BITS & ~(1 << bt.GFX_EQUATION_SHIFT))']
        prefix = 'bt.GFX_EQUATION_'
    else:
        fields = []
        prefix = 'bt.Blend.'
    fields.extend(f'({prefix}{mode} << bt.GFX_BLEND{slot}_SHIFT)' for slot, mode in enumerate(modes, 1))
    return ' | '.join(fields)


# Each case supplies flags, blend word, packed BGRA8 and three RGBA8 expectations.
cases = {name: (blend_flags(modes), '0', 0xff00ff00, [expected[m] for m in modes])
         for name, modes in variants.items()}
slot_extras = {}
if args.color_ops or args.slot_blend:
    custom = 'bt.GFX_FLAG_CUSTOM_BLEND | bt.GFX_EQUATION_BITS'
    unit = '(bt.FACTOR_ONE | (bt.FACTOR_ONE << bt.DEST_FACTOR_SHIFT))'
    add = f'{unit} | ({unit} << bt.ALPHA_SHIFT)'
    split = f'bt.FACTOR_DST_ALPHA | (({unit} | (bt.COMBINE_REVERSE_SUBTRACT << bt.COMBINE_SHIFT)) << bt.ALPHA_SHIFT)'
    summed = [(255, 255, 0, 255)] * 3
if args.raster:
    quad = [(-1, 1), (1, 1), (1, -1), (-1, -1)]
    triangles = [quad[i] for i in (0, 1, 2, 0, 2, 3)]
    # Axis-aligned edges through pixel centers (212.5,262.5) to (637.5,787.5).
    outline = [(-0.5, 0.5), (0.5, 0.5), (-0.5, -0.5)]
    lines = [outline[i] for i in (0, 1, 1, 2, 2, 0)]
    # Same two triangles or same three edges. Test both Z limits with D32F equality.
    raster = {
        'triangles': ('bt.Topology.TRIANGLES', triangles, 0.5, 'triangles'),
        'tri_fan': ('bt.Topology.TRI_FAN', quad, 0.5, 'triangles'),
        'tri_strip': ('bt.Topology.TRI_STRIP', [quad[i] for i in (1, 2, 0, 3)], 0.5, 'triangles'),
        'clamp_near': ('bt.Topology.TRIANGLES | bt.GFX_DEPTH_CLAMP', triangles, -0.5, 'triangles'),
        'clamp_far': ('bt.Topology.TRIANGLES | bt.GFX_DEPTH_CLAMP', triangles, 1.5, 'triangles'),
        'lines': ('bt.Topology.LINES', lines, 0.5, 'lines'),
        'line_strip': ('bt.Topology.LINE_STRIP', outline + outline[:1], 0.5, 'lines'),
        'wireframe': ('bt.Topology.TRIANGLES | bt.GFX_WIREFRAME', outline, 0.5, 'lines'),
        'wide_strip': ('bt.Topology.LINE_STRIP | (56 << bt.GFX_LINE_WIDTH_SHIFT)', outline + outline[:1], 0.5, 'line_strip'),
        'wide_wireframe': ('bt.GFX_WIREFRAME | (56 << bt.GFX_LINE_WIDTH_SHIFT)', outline, 0.5, 'wireframe'),
    }
    cases = {name: ('0', '0', 0xff00ff00, [(191, 64, 0, 191)] * 3) for name in raster}
elif args.slot_blend:
    slot_flags = 'bt.GFX_FLAG_SLOT_BLEND | bt.GFX_EQUATION_BITS'
    sub_max = ('SLOT_UNIT | (bt.COMBINE_SUBTRACT << bt.COMBINE_SHIFT) | '
               '((SLOT_UNIT | (bt.COMBINE_MAX << bt.COMBINE_SHIFT)) << bt.ALPHA_SHIFT)')
    rsub_min = ('SLOT_UNIT | (bt.COMBINE_REVERSE_SUBTRACT << bt.COMBINE_SHIFT) | '
                '((SLOT_UNIT | (bt.COMBINE_MIN << bt.COMBINE_SHIFT)) << bt.ALPHA_SHIFT)')
    # C = (0.2, 0.8, 0.6, 0.8): exact integers on MRT0 and well clear of .5 on MRT1-3.
    const_rgba = (0.2, 0.8, 0.6, 0.8)
    const_lerp = ('bt.FACTOR_CONSTANT_COLOR | (bt.FACTOR_ONE_MINUS_CONSTANT_COLOR << bt.DEST_FACTOR_SHIFT) | '
                  '(bt.FACTOR_CONSTANT_ALPHA << bt.ALPHA_SHIFT)')
    const_mul = 'bt.FACTOR_CONSTANT_COLOR | (bt.FACTOR_CONSTANT_ALPHA << bt.ALPHA_SHIFT)'
    const_inv_dst = ('(bt.FACTOR_ONE_MINUS_CONSTANT_COLOR << bt.DEST_FACTOR_SHIFT) | '
                     '(bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA << (bt.ALPHA_SHIFT + bt.DEST_FACTOR_SHIFT))')
    const_alpha_lerp = ('bt.FACTOR_CONSTANT_ALPHA | (bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA << bt.DEST_FACTOR_SHIFT) | '
                        '(bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA << bt.ALPHA_SHIFT)')
    cases = {
        'shared_add': (custom, add, 0xff00ffff, summed),
        'slot_add': (slot_flags, 'bt.GfxBlendDesc.SIZE', 0xff00ffff, summed),
        'slot_mixed': (slot_flags, 'bt.GfxBlendDesc.SIZE', 0xff00ffff,
                       [(48, 16, 0, 0), (127, 0, 0, 191), (0, 191, 0, 64)]),
        'slot_const': (slot_flags, 'bt.GfxBlendDesc.SIZE', 0xcc00cc66,
                       [(38, 51, 0, 153), (51, 51, 0, 13), (166, 102, 0, 38)]),
    }
    slot_extras = {
        'shared_add': ((), ()),
        'slot_add': ([add] * 4, ()),
        'slot_mixed': ([add, split, sub_max, rsub_min], ()),
        'slot_const': ([const_lerp, const_mul, const_inv_dst, const_alpha_lerp], const_rgba),
    }
elif args.color_ops:
    cases = {
        'opaque': ('0', '0', 0xff00ff00, [(191, 64, 0, 191)] * 3),
        'additive': (blend_flags(['ADDITIVE'] * 3), 'bt.Blend.ADDITIVE', 0xff00ffff, summed),
        'custom_add': (custom, add, 0xff00ffff, summed),
        'split': (custom, split, 0x0000ff00, [(48, 16, 0, 0)] * 3),
    }
    # Evaluate named operations independently of their hardware truth-table codes.
    def logic(s, d):
        return (0, ~(s | d), ~s & d, ~s, s & ~d, ~d, s ^ d, ~(s & d),
                s & d, ~(s ^ d), d, ~s | d, s, s | ~d, s | d, -1)

    names = ('CLEAR NOR AND_INVERTED COPY_INVERTED AND_REVERSE INVERT XOR NAND '
             'AND EQUIVALENT NO_OP OR_INVERTED COPY OR_REVERSE OR SET').split()
    for op, primary, secondary in zip(names, logic(0xff00ff00, 0xff0000ff), logic(0xbf0040bf, 0x4000ff40)):
        rgba = tuple((secondary & 0xffffffff).to_bytes(4, 'little'))
        cases[op.lower()] = ('bt.GFX_FLAG_LOGIC', 'bt.LOGIC_' + op, primary & 0xffffffff, [rgba] * 3)

with tempfile.TemporaryDirectory(prefix='bench_bifrost_amd_mrt.') as directory:
    binaries = {}
    for name, (flags, word, _, _) in cases.items():
        binary = Path(directory) / name
        asm = binary.with_suffix('.asm')
        text = 'import "std/os/time.asm" as ostime\n' + source.replace('COLOR_FLAGS', flags).replace('BLEND_WORD', word)
        edges = False
        if args.raster:
            topology, points, z, reference = raster[name]
            edges = reference != 'triangles'
            depth, = struct.unpack('<I', struct.pack('<f', max(0.0, min(z, 1.0))))
            text = text.replace('RASTER_DEPTH', hex(depth))
            vertices = []
            for x, y in points:
                words = struct.unpack('<8I', struct.pack('<8f', x, y, z, 1, 0, 1, 0, 1))
                vertices.append('\tdword ' + ', '.join(hex(word) for word in words))
            text = text.replace('RASTER_VERTICES', '\n'.join(vertices)).replace('RASTER_TOPOLOGY', topology)
            text = text.replace('RASTER_COUNT', str(len(points))).replace('RASTER_BYTES', str(32 * len(points)))
        text = text.replace('READBACK_CHECKS', readback(edges, name.startswith('wide_')))
        if args.slot_blend:
            blends, constants = slot_extras[name]
            lines = []
            for slot, expr in enumerate(blends):
                lines.append(f'\t\t\tmovi @t0:32, {expr}')
                lines.append(f'\t\t\tmem32[stack + frame.gdesc + bt.GfxBlendDesc.blends + {slot * 4}] = t0:32')
            for channel, value in enumerate(constants):
                bits, = struct.unpack('<I', struct.pack('<f', value))
                lines.append(f'\t\t\tmovi @t0:32, {bits:#x}')
                lines.append(f'\t\t\tmem32[stack + frame.gdesc + bt.GfxBlendDesc.constants + {channel * 4}] = t0:32')
            text = text.replace('\nSLOT_SETUP', ('\n' + '\n'.join(lines)) if lines else '')
        asm.write_text(text)
        compiler = os.environ.get('SAP') or os.environ.get('SAPPHIRE') or root / 'sapphire'
        build = subprocess.run([compiler, 'build', '--target', 'sysv_x64', asm, '-o', binary])
        if build.returncode:
            sys.exit(f'{name}: Sapphire build failed ({build.returncode})')
        binary.chmod(0o700)
        binaries[name] = binary
        if args.raster:
            print(f'{name}: topology={topology}, vertices={len(points)}, z={z}, reference={reference}')
        else:
            print(f'{name}: flags={flags}, blend={word}')
    if not args.run:
        sys.exit(0)

    samples = {name: [] for name in cases}
    device = None
    if exact:
        # Williams design balances positions and ordered neighbors over a full cycle.
        names = list(cases)
        count = len(names)
        offsets = [(i + 1) // 2 if i % 2 else -(i // 2) for i in range(count)]
        rows = [[names[(i + j) % count] for j in offsets] for i in range(count)]
        if count % 2:
            rows += [row[::-1] for row in rows]
        orders = itertools.cycle(rows)
    else:
        orders = itertools.cycle(itertools.permutations(cases))
    for index in range(args.rounds):
        for name in next(orders):
            run = subprocess.run([binaries[name]], stdout=subprocess.PIPE)
            if exact and run.returncode == 110:
                capability = 'CAP_RASTER_MODES' if args.raster else 'requested color capabilities'
                sys.exit(f'{name}: adapter lacks {capability}')
            if run.returncode or len(run.stdout) != 28:
                sys.exit(f'{name}: fixture exit {run.returncode}, got {len(run.stdout)} of 28 bytes')
            elapsed, primary, *pixels, current = struct.unpack('<QI4s4s4sI', run.stdout)
            if device is not None and current != device:
                sys.exit('adapter changed between samples')
            device = current
            _, _, want_primary, targets = cases[name]
            if not elapsed or primary != want_primary:
                sys.exit(f'{name}: elapsed={elapsed} ns, MRT0={primary:#x}, expected {want_primary:#x}')
            for slot, (pixel, want) in enumerate(zip(pixels, targets), 1):
                tolerance = 0 if exact else 1
                if any(abs(a-b) > tolerance for a, b in zip(pixel, want)):
                    sys.exit(f'{name}: MRT{slot} expected RGBA={want}, got {tuple(pixel)}')
            samples[name].append(elapsed / args.iterations / 1000)

    print(f'AMD {device:#06x}, {args.memory}, 850x1050 BGRA8 + 3 RGBA8 + D32F, PM4 validation, wall us/frame (record through wait); '
          f'{args.instances} instance(s), {args.warmup} warmup + {args.iterations} timed per round')
    reference = 'shared_add' if args.slot_blend else 'additive' if args.equations else 'opaque'
    for name, values in samples.items():
        if args.raster:
            reference = raster[name][3]
        baseline = samples[reference]
        median = statistics.median(values)
        p95 = sorted(values)[math.ceil(len(values) * .95) - 1]
        if exact:
            ratio = statistics.median(value / base for value, base in zip(values, baseline))
            comparison = f'{ratio:.3f}x {reference}, median paired ratio'
        else:
            comparison = f'{median/statistics.median(baseline):.3f}x opaque'
        print(f'{name}: median={median:.3f} batch-p95={p95:.3f} us/frame ({comparison}) rounds:',
              *(f'{v:.3f}' for v in values))
PY
