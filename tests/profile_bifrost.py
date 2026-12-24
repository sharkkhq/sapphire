#!/usr/bin/env python3
"""Linux x64: profile Bifrost test executables, excluding compilers and QEMU."""

import argparse
import bisect
import collections
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SUITES = {
    'bench_bifrost_ergo': ['bench_ergo'],
    'test_bifrost_cpu': ['rt_sse2', 'rt_avx2'],
    'test_bifrost_cpu_raster': ['raster_sse2', 'raster_avx2'],
    'test_bifrost_three_cpu': ['three_avx2_bench'],
    'test_bifrost_formats_live': ['formats_cpu_x64', 'formats_amd_low', 'formats_amd_high'],
    'test_bifrost_mip_live': ['mip_cpu_avx2', 'mip_cpu_sse2', 'mip_cpu_ir',
                              'mip_amd_power_low', 'mip_amd_power_high'],
    'test_bifrost_shader_ir_auto': ['auto_lower', 'live_ir_amd'],
    'test_bifrost_220_cad': ['t220_x64'],
    'test_bifrost_253_259': ['s2_x64'],
    'test_bifrost_ui2d_live': ['ui2d_cpu_x64', 'ui2d_amd_x64'],
    'test_bifrost_ergo': ['pack_tex_x64', 'ergo_cpu_x64', 'ergo_amd_low', 'ergo_amd_high'],
    'test_bifrost_scene_game': ['game_x64'],
    'bench_bifrost': ['bf_bench'],
}

# Tests own temporary build directories. Capture only the selected native binaries
# and their exact maps before the usual test cleanup runs.
CAPTURE = '''#!/bin/bash
set -eu
out=''
prev=''
for p in "$@"; do
    if [[ $prev == -o ]]; then out=$p; fi
    prev=$p
done
case "${out##*/}" in
    @TARGETS@)
        dest="${0%/*}/${out##*/}"
        "$COMPILER" "$@" --map "$dest.map"
        install -m700 "$out" "$dest";;
    *) exec "$COMPILER" "$@";;
esac
'''


def profile(binary, repeats):
    symbols = {}
    for line in binary.with_suffix('.map').read_text().splitlines():
        if line.startswith('0x'):
            address, name = line.split(maxsplit=1)
            symbols.setdefault(int(address, 16), name)
    addresses = sorted(symbols)
    hits = collections.Counter()
    timings = collections.defaultdict(list)
    # Scale the period for short fixtures without flooding perf on larger scenes.
    stat = subprocess.run(['perf', 'stat', '-x;', '-e', 'cycles:u,instructions:u,branches:u,branch-misses:u',
                           '--', binary], capture_output=True, text=True, check=True)
    counters = {}
    for line in stat.stderr.splitlines():
        fields = line.split(';')
        if len(fields) >= 3 and fields[0].isdigit():
            counters[fields[2]] = int(fields[0])
    period = max(1009, counters['cycles:u'] // 3000)
    reference = {}
    if binary.name in ('ergo_amd_low', 'ergo_amd_high'):
        reference = dict(line.split('=', 1) for line in stat.stdout.splitlines() if '=' in line)
        if not reference.get('ERGO_AMD_HASH') or reference.get('RES_ALIVE') != '0':
            raise RuntimeError(f'invalid frame or resource leak in {binary.name}')
    for _ in range(repeats):
        data = binary.with_suffix('.data')
        subprocess.run(['perf', 'record', '-q', '-e', 'cycles:u', '-c', str(period), '-o', data,
                        '--', binary], stdout=subprocess.DEVNULL, check=True)
        output = subprocess.check_output([binary], text=True)
        if reference:
            frame = dict(line.split('=', 1) for line in output.splitlines() if '=' in line)
            for key in ('ERGO_AMD_HASH', 'RES_ALIVE'):
                if frame.get(key) != reference[key]:
                    raise RuntimeError(f'{binary.name}: inconsistent {key}')
        for line in output.splitlines():
            key, _, value = line.partition('=')
            if key.endswith('_NS') and value.isdecimal():
                timings[key].append(int(value))
        ips = subprocess.check_output(['perf', 'script', '-i', data, '-F', 'ip'], text=True)
        data.unlink()
        for ip in ips.split():
            index = bisect.bisect_right(addresses, int(ip, 16)) - 1
            hits[symbols[addresses[index]] if index >= 0 else 'unknown'] += 1
    if not hits:
        raise RuntimeError(f'no user cycle samples for {binary.name}')
    return {'counters': counters, 'period': period, 'repeats': repeats,
            'cycle_samples': hits.total(), 'symbols': dict(hits.most_common()),
            'median_ns': {k: statistics.median(v) for k, v in timings.items()},
            'p95_ns': {k: sorted(v)[(95 * len(v) - 1) // 100] for k, v in timings.items()}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path, help='new directory for JSON reports')
    parser.add_argument('--repeats', type=int, default=5)
    parser.add_argument('--suite', action='append', choices=SUITES)
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error('--repeats must be positive')
    if not Path('/dev/dri/renderD128').exists() and (not args.suite or 'bench_bifrost' in args.suite):
        parser.error('full run requires live AMD; select CPU workloads with --suite')
    output = args.output.resolve()
    output.mkdir(parents=True)
    results = {}
    with tempfile.TemporaryDirectory() as tmp:
        capture = Path(tmp) / 'capture'
        env = dict(os.environ, SAP=str(capture), SAPPHIRE=str(capture), COMPILER=str(ROOT / 'sapphire'))
        for suite in dict.fromkeys(args.suite or SUITES):
            capture.write_text(CAPTURE.replace('@TARGETS@', '|'.join(SUITES[suite])))
            capture.chmod(0o700)
            cmd = ['bash', f'tests/{suite}.sh']
            if suite.startswith('bench_'):
                cmd.append(output / f'{suite}.json')
            with (output / f'{suite}.log').open('w') as log:
                subprocess.run(cmd, env=env, cwd=ROOT, stdout=log, check=True)
            for name in SUITES[suite]:
                binary = Path(tmp) / name
                if not binary.exists():
                    print(f'{name}: not built; see {suite}.log')
                    results[name] = {'skipped': True, 'log': f'{suite}.log'}
                    continue
                result = profile(binary, args.repeats)
                results[name] = result
                print(name, result['cycle_samples'], list(result['symbols'].items())[:3], flush=True)
            (output / 'profiles.json').write_text(json.dumps(results, indent=2) + '\n')


if __name__ == '__main__':
    main()
