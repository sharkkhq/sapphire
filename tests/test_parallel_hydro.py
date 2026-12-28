#!/usr/bin/env python3
"""Compare cold direct Hydro builds and allocation diagnostics across schedules."""

import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
from uuid import uuid4


SAPPHIRE = os.environ.get('SAPPHIRE', './sapphire')
SCHEDULES = ((1, False), (2, False), (4, False), (4, True), (4, False), (8, True))
COUNT = 257
VIOLATIONS = (39, 195)


def fixture(invalid):
    # Keep more values live across a mutating call than fit in saved registers.
    # Interleave these bodies with frameless leaves to exercise worker reuse.
    body = ['region text', '\texport function empty(): u64', '\t\treturn 0', '\tend',
            '\tnoinline function bump(data: *u64): u64',
            '\t\tdata[0] += 1', '\t\treturn data[0]', '\tend']
    checks = []
    for i in range(COUNT):
        body.append(f'\texport noinline function step{i}(data: *u64): u64')
        if i % 2:
            if invalid and i in VIOLATIONS:
                body.append('\t\tstack_max 0')
            body.extend(f'\t\tlocal value{j} = data[{j}]' for j in range(12))
            body.append('\t\tlocal total = bump(data)')
            body.extend(f'\t\ttotal += value{j} * {j + 1}' for j in range(12))
            body.append(f'\t\treturn total + {i}')
            expected = 2 + sum(j * j for j in range(1, 13)) + i
            checks.append('\t\tdata[0] = 1')
        else:
            body.append(f'\t\treturn data[1] + {i}')
            expected = 2 + i
        body.append('\tend')
        checks.append(f'\t\tif step{i}(&data[0]) ~= {expected} then return 1 end')
    body.extend(['\texport function main(): i64', '\t\tlocal data: [12]u64'])
    body.extend(f'\t\tdata[{j}] = {j + 1}' for j in range(12))
    return '\n'.join([*body, *checks, '\t\treturn 0', '\tend', 'end', ''])


def invoke(args, jobs, reverse, status):
    env = os.environ.copy()
    env.pop('SAPPHIRE_SCHED_REVERSE', None)
    if reverse:
        env['SAPPHIRE_SCHED_REVERSE'] = '1'
    result = subprocess.run([SAPPHIRE, *args, '-j', str(jobs)], env=env,
                            capture_output=True, timeout=30)
    assert result.returncode == status, (reverse, result)
    return result.stdout, result.stderr


def exercise(root, target, runner):
    source = root / 'pool.hydro'
    bad = root / 'bad.hydro'
    source.write_text(fixture(False))
    invalid = fixture(True)
    bad.write_text(invalid)
    first_error = invalid.splitlines().index('\t\tstack_max 0') + 1
    build = ['build', '--target', target, '--no-cache', '--no-legacy-hydro-text', '--debug']
    for index, (jobs, reverse) in enumerate(SCHEDULES):
        output = root / f'{target}-{index}'
        report = output.with_suffix('.json')
        streams = invoke([*build, '--cache-report', report, source, '-o', output], jobs, reverse, 0)
        stats = json.loads(report.read_bytes())
        assert stats['workers_used'] == (0 if jobs == 1 else jobs), stats['workers_used']
        assert stats['lowered_fns'] == stats['encoded_fns'] == COUNT + 3, stats
        assert stats['parallel_lowered_fns'] == (0 if jobs == 1 else COUNT + 3), stats['parallel_lowered_fns']
        order = [entry['name'] for entry in stats['functions']]
        provenance = output.with_suffix('.defogger').read_bytes()
        if jobs == 1:
            baseline = streams, output.read_bytes(), order, provenance
            assert baseline[1] and len(order) == COUNT + 3
            if runner is not None:
                output.chmod(0o700)
                subprocess.run([*runner, output], check=True, timeout=10)
        else:
            assert streams == baseline[0], (target, jobs, reverse, streams)
            assert output.read_bytes() == baseline[1], (target, jobs, reverse, 'image')
            assert order == baseline[2], (target, jobs, reverse, 'report order')
            assert provenance == baseline[3], (target, jobs, reverse, 'provenance')

        failure = invoke([*build, bad, '-o', root / 'invalid'], jobs, reverse, 1)
        contracts = invoke(['check', '--contracts', '--json', '--target', target, bad], jobs, reverse, 1)
        if jobs == 1:
            assert f'{bad}:{first_error}: error: stack_max violated'.encode() in failure[1], failure
            rows = json.loads(contracts[0])['contracts']
            violations = [row for row in rows if row['status'] == 'violated']
            assert [row['symbol'] for row in violations] == [f'step{i}' for i in VIOLATIONS], violations
            assert all(row['peak_stack'] > 0 for row in violations)
            leaves = {f'step{i + 1}' for i in VIOLATIONS}
            assert [row['peak_stack'] for row in rows if row['symbol'] in leaves] == [0, 0]
            diagnostics = failure, contracts
        else:
            assert (failure, contracts) == diagnostics, (target, jobs, reverse, 'diagnostics')


def main():
    os.chdir(Path(__file__).resolve().parents[1])
    root = Path('build') / f'parallel-hydro-{uuid4().hex}'
    root.mkdir(parents=True)
    try:
        for target, machine in [('sysv_x64', 'x86_64'), ('aapcs64', 'aarch64')]:
            emulator = shutil.which(f'qemu-{machine}') or shutil.which(f'qemu-{machine}-static')
            native = platform.system() == 'Linux' and platform.machine() == machine
            exercise(root, target, [] if native else [emulator] if emulator else None)
            print(f'PASS: {target} Hydro schedules, register pressure and diagnostics')
    finally:
        shutil.rmtree(root)


if __name__ == '__main__':
    main()
