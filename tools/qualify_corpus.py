#!/usr/bin/env python3
"""Offline six-ABI regression gate. See docs/milestone8-downstream.md for pins."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = Path('tests/fixtures/qualification')
REFERENCE = '165f5c0317106e88f4426954e01a84ad242dcaa3'
# Exact raw region, then (code_bytes, stack_peak, saves, spills, calls) per symbol.
X64 = ('4801f74889f84883c007c3', {
    'fold': {'finish': (18, 0, 0, 0, 0), 'fold': (40, 16, 0, 0, 0), 'main': (169, 56, 0, 4, 2)},
    'pair': {'split': (54, 24, 0, 2, 0), 'main': (51, 24, 0, 1, 1)},
})
WIN64 = ('4801d14889c84883c007c3', {
    'fold': {'finish': (18, 0, 0, 0, 0), 'fold': (40, 16, 0, 0, 0), 'main': (173, 88, 0, 4, 2)},
    'pair': {'split': (54, 24, 0, 2, 0), 'main': (53, 56, 0, 1, 1)},
})
ARM = ('0000018b001c0091c0035fd6', {
    'fold': {'finish': (24, 0, 0, 0, 0), 'fold': (52, 16, 0, 0, 0), 'main': (172, 48, 1, 4, 2)},
    'pair': {'split': (56, 16, 0, 1, 0), 'main': (64, 16, 1, 1, 1)},
})
TARGETS = {'sysv_x64': X64, 'aapcs64': ARM, 'win64_x64': WIN64,
           'win64_a64': ARM, 'darwin_x64': X64, 'darwin_a64': ARM}
EXITS = {'fold': 47, 'pair': 34}
FIELDS = ('code_bytes', 'stack_peak', 'saves', 'spills', 'calls')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_typed(target, name, cost, contracts, proof):
    expected = TARGETS[target][1][name]
    for rows in (cost['routines'], contracts['contracts']):
        require(sorted(r['symbol'] for r in rows) == sorted(expected), 'wrong routine set')
    for row in cost['routines']:
        actual = tuple(row[k] for k in FIELDS)
        require(actual == expected[row['symbol']], f"{row['symbol']} cost changed: {actual}")
        require(row['target'] == target and row['stack_net'] == 0 and
                row['abi_status'] == row['abi'] == row['budget'] == 'proven', 'ABI or budget failed')
    require(contracts['target'] == target and contracts['ok'] is True and not contracts['findings'] and
            contracts['summary'] == dict(proven=len(expected), violated=0, unproven=0, findings=0) and
            all(r['status'] == 'proven' for r in contracts['contracts']), 'contracts not proven')

    symbol = {'pair': 'split', 'fold': 'finish'}[name]
    require(proof['target'] == target and proof['ok'] is True and
            proof['summary'] == dict(proven=1, violated=0, unproven=0, bounded=0, trusted=0) and
            len(proof['routines']) == 1, 'missing or unexpected proof')
    routine = proof['routines'][0]
    require(routine['target'] == target and routine['symbol'] == symbol and
            routine['status'] == 'proven' and routine['boundary'] == 'complete' and
            routine['assumes'] == 0 and routine['bound'] == 0, 'proof boundary changed')


def verify_header(target, image):
    arm = TARGETS[target] is ARM
    if target.startswith('win64'):
        offset = int.from_bytes(image[60:64], 'little')
        signature = b'PE\0\0' + (b'\x64\xaa' if arm else b'\x64\x86')
        valid = image.startswith(b'MZ') and image.startswith(signature, offset)
    elif target.startswith('darwin'):
        valid = image.startswith(b'\xcf\xfa\xed\xfe' + bytes([12 if arm else 7, 0, 0, 1]))
    else:
        valid = image.startswith(b'\x7fELF\x02\x01') and image[18:20] == (b'\xb7\0' if arm else b'>\0')
    require(valid, f'wrong executable format or machine for {target}')


def run(record, args, expected=0):
    command = list(map(str, args))
    entry = {'argv': command}
    record['commands'].append(entry)
    result = subprocess.run(command, capture_output=True, timeout=60)
    entry['exit'] = result.returncode
    require(result.returncode == expected,
            f'{command}: expected {expected}, got {result.returncode}: {result.stderr[-500:]!r}')
    return result.stdout


def qualify(report, work):
    require(platform.system() == 'Linux' and platform.machine() == 'x86_64',
            'requires native Linux x86-64 and qemu-aarch64')
    compiler = Path(os.environ.get('SAPPHIRE', './sapphire')).resolve()
    report['compiler_sha256'] = hashlib.sha256(compiler.read_bytes()).hexdigest()
    for target, (exact, _) in TARGETS.items():
        for name in ('exact', *EXITS):
            source = FIXTURES / (name + ('.asm' if name == 'exact' else '.hydro'))
            cold = None
            for phase, jobs in [('cold', 1), ('warm', 4), ('rebuild', 4)]:
                row = dict(target=target, source=str(source), phase=phase, jobs=jobs, commands=[], ok=False)
                report['results'].append(row)
                output = work / f'{target}-{name}-{phase}'
                cache = ['--cache-dir', work / 'cache']
                if phase == 'rebuild':
                    cache = ['--no-cache']
                flags = ['-t', target, *cache]
                cache_report = output.with_suffix('.json')
                run(row, [compiler, 'build', *flags, '-j', jobs, '--cache-report', cache_report,
                          source, '-o', output])
                row['image_hit'] = json.loads(cache_report.read_text())['image_hit']
                require(row['image_hit'] is (phase == 'warm'), 'unexpected cache state')
                image = output.read_bytes()
                row['sha256'] = hashlib.sha256(image).hexdigest()
                if cold is None:
                    cold = image
                require(image == cold, 'non-deterministic image')
                if name == 'exact':
                    require(image.hex() == exact, f'exact region changed: {image.hex()}')
                else:
                    verify_header(target, image)
                    row['cost'] = json.loads(run(row, [compiler, 'inspect', 'cost', '--json', '-t', target, source]))
                    for key in ('contracts', 'prove'):
                        row[key] = json.loads(run(row, [compiler, 'check', '--' + key, '--json', *flags, source]))
                    verify_typed(target, name, row['cost'], row['contracts'], row['prove'])
                    if target in ('sysv_x64', 'aapcs64'):
                        output.chmod(0o700)
                        runner = [] if target == 'sysv_x64' else ['qemu-aarch64']
                        require(run(row, [*runner, output], EXITS[name]) == b'', 'unexpected stdout')
                row['ok'] = True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', required=True, type=Path)
    output = parser.parse_args().output.resolve()
    os.chdir(ROOT)
    report = dict(reference=REFERENCE, results=[], ok=False)
    work = Path(f'.qualify-corpus-{os.getpid()}')
    try:
        work.mkdir()
        try:
            qualify(report, work)
        finally:
            shutil.rmtree(work)
        report['ok'] = True
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        report['error'] = str(error)
        print(error, file=sys.stderr)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2) + '\n')
    return int(not report['ok'])


if __name__ == '__main__':
    sys.exit(main())
