#!/usr/bin/env python3
"""Time full self-builds on Linux. Verify each output outside the timed interval."""

import argparse
import hashlib
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]


def build(compiler, target, output):
    command = [compiler, 'build', '-t', target, 'src/sapphire.asm', '-o', output]
    start = time.perf_counter_ns()
    with subprocess.Popen(command, cwd=ROOT) as process:
        _, status, usage = os.wait4(process.pid, 0)
        elapsed = time.perf_counter_ns() - start
        process.returncode = os.waitstatus_to_exitcode(status)
        if process.returncode:
            raise subprocess.CalledProcessError(process.returncode, command)
    return elapsed / 1e6, usage.ru_maxrss / 1024, usage.ru_minflt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('compilers', nargs='*', type=Path, default=[ROOT / 'sapphire'])
    parser.add_argument('-t', '--target', default='sysv_x64')
    parser.add_argument('-n', '--runs', type=int, default=11)
    args = parser.parse_args()
    if args.runs < 1:
        parser.error('runs must be positive')
    results = {path.resolve(): [] for path in args.compilers}
    expected = None
    with tempfile.TemporaryDirectory() as directory:
        output = Path(directory) / 'sapphire'
        for iteration in range(args.runs + 1):
            for compiler in results:
                sample = build(compiler, args.target, output)
                digest = hashlib.sha256(output.read_bytes()).hexdigest()
                if expected is None:
                    expected = digest
                elif digest != expected:
                    raise SystemExit(f'{compiler}: self-build differs: {digest} != {expected}')
                output.unlink()
                if iteration:
                    results[compiler].append(sample)
    for compiler, samples in results.items():
        elapsed, rss, faults = zip(*samples)
        print(f'{compiler} {args.target} n={len(samples)}: median {statistics.median(elapsed):.2f} ms, '
              f'median peak RSS {statistics.median(rss):.2f} MiB (max {max(rss):.2f}), '
              f'median {statistics.median(faults):g} minor faults')


if __name__ == '__main__':
    main()
