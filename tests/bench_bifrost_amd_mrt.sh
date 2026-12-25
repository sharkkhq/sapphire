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
parser.add_argument('--memory', choices=('readback', 'mapped-gpu'), default='readback')
parser.add_argument('--power', choices=('low', 'high'), default='high')
parser.add_argument('--warmup', type=int, default=10, help='untimed frames per batch (default 10)')
parser.add_argument('--iterations', type=int, default=100, help='timed frames per batch (default 100)')
parser.add_argument('--rounds', type=int, default=3, help='batches per variant, rotating order (default 3)')
args = parser.parse_args()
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
# Half-green over red separates all four blend equations, even after UNORM rounding.
splice('\tv4 = pick_id', '\tend_shader\nend\n\norg', ''.join(
    f'\tv{i} = {value}\n' for i, value in enumerate([0.0, 0.5, 0.0, 0.5] * 3, 4)))
replace('bt.Format.R32U', 'bt.Format.RGBA8', 2)
splice('verts_far_red:', 'align 4\n_start:')
replace('a2 = 192', 'a2 = 96')
splice('rt_sm: bt.Texture,', 'tdesc: bt.TextureDesc')
splice('pipe_masked: bt.Handle,', 'cmd: bt.Cmd')
replace('push_val: u32[4]', 'result: u64[4]')
splice('movi @t0, bt.GfxFlags.NO_BLUE', 'addr_stack @a0, frame.tdesc')
replace('addr_stack @a2, frame.pipe_mrt', '''addr_stack @a2, frame.pipe_mrt
			movi @t0:32, SECONDARY_FLAGS
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32''')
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
replace('movi @t0:32, 0xCAFE0001', '''movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.clear_r] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.clear_r] = t0:32''')
splice('// Clear all four colors without a draw.', '// Depth D32F clear')
splice('// Pass B:', 'addr_stack @a0, frame.cmd\n\t\t\tinvoke bf.finish')
splice('// Draw 2:', 'addr_stack @a0, frame.cmd\n\t\t\tinvoke bf.end_pass\n\t\t\tif r0 ~= bt.Status.OK then\n\t\t\t\terr = 34')
splice('// Draw 1:', 'addr_stack @a0, frame.dr')
splice('t0 = mem64[stack + frame.pipe_masked]', 't0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]')
splice('addr_stack @t0, frame.push_val', 't0 = mem64[stack + frame.pipe_mrt]')
splice('\t\t\t// ---- Verify Case A', '\t\t\t.fail:', '''			p0 -= 1
			if p0 ~= 0 then
				goto .next_frame
			end
			invoke ostime.clock_monotonic_ns
			r0 -= p1
			mem64[stack + frame.result] = r0
''' + ''.join(f'''			t0 = mem64[stack + frame.{target} + bt.Texture.cpu_va]
			if t0 == 0 then
				err = 81
				goto .fail
			end
			t1:32 = mem32[t0]
			movi @a0, 525 * P_BIG + 425 * 4
			a1:32 = mem32[t0 + a0]
			if a1:32 ~= t1:32 then
				err = 82
				goto .fail
			end
			movi @a0, 1049 * P_BIG + 849 * 4
			a1:32 = mem32[t0 + a0]
			if a1:32 ~= t1:32 then
				err = 83
				goto .fail
			end
			mem32[stack + frame.result + {8 + 4*i}] = t1:32
''' for i, target in enumerate(('rt_col', 'rt_mrt1', 'rt_mrt2', 'rt_mrt3'))) + '''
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
    sys.exit(f'{fixture}: expected one full-screen draw and one wait per frame')

variants = {'opaque': ['OPAQUE'] * 3, 'mixed': ['ALPHA', 'PREMUL', 'ADDITIVE'],
            'additive': ['ADDITIVE'] * 3}
expected = {'OPAQUE': (0, 128, 0, 128), 'ALPHA': (128, 64, 0, 128),
            'PREMUL': (128, 128, 0, 128), 'ADDITIVE': (255, 128, 0, 128)}
with tempfile.TemporaryDirectory(prefix='bench_bifrost_amd_mrt.') as directory:
    binaries = {}
    for name, modes in variants.items():
        flags = ' | '.join(f'(bt.Blend.{mode} << bt.GFX_BLEND{slot}_SHIFT)' for slot, mode in enumerate(modes, 1))
        binary = Path(directory) / name
        asm = binary.with_suffix('.asm')
        asm.write_text('import "std/os/time.asm" as ostime\n' + source.replace('SECONDARY_FLAGS', flags))
        compiler = os.environ.get('SAP') or os.environ.get('SAPPHIRE') or root / 'sapphire'
        build = subprocess.run([compiler, 'build', '--target', 'sysv_x64', asm, '-o', binary])
        if build.returncode:
            sys.exit(f'{name}: Sapphire build failed ({build.returncode})')
        binary.chmod(0o700)
        binaries[name] = binary
        print(f'{name}: {flags}')
    if not args.run:
        sys.exit(0)

    samples = {name: [] for name in variants}
    device = None
    orders = itertools.cycle(itertools.permutations(variants))
    for index in range(args.rounds):
        for name in next(orders):
            run = subprocess.run([binaries[name]], stdout=subprocess.PIPE)
            if run.returncode or len(run.stdout) != 28:
                sys.exit(f'{name}: fixture exit {run.returncode}, got {len(run.stdout)} of 28 bytes')
            elapsed, primary, *pixels, current = struct.unpack('<QI4s4s4sI', run.stdout)
            if device is not None and current != device:
                sys.exit('adapter changed between samples')
            device = current
            if not elapsed or primary != 0xff00ff00:
                sys.exit(f'{name}: invalid elapsed={elapsed} ns or MRT0={primary:#x}')
            for slot, (pixel, mode) in enumerate(zip(pixels, variants[name]), 1):
                if any(abs(a-b) > 1 for a, b in zip(pixel, expected[mode])):
                    sys.exit(f'{name}: MRT{slot} {mode} expected RGBA={expected[mode]}, got {tuple(pixel)}; check secondary blend support')
            samples[name].append(elapsed / args.iterations / 1000)

    print(f'AMD {device:#06x}, {args.memory}, 850x1050 BGRA8 + 3 RGBA8 + D32F, PM4 validation, wall us/frame (record through wait); '
          f'{args.warmup} warmup + {args.iterations} timed per round')
    baseline = statistics.median(samples['opaque'])
    for name, values in samples.items():
        median = statistics.median(values)
        p95 = sorted(values)[math.ceil(len(values) * .95) - 1]
        print(f'{name}: median={median:.3f} batch-p95={p95:.3f} us/frame ({median/baseline:.3f}x opaque) rounds:',
              *(f'{v:.3f}' for v in values))
PY
