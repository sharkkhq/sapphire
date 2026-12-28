#!/usr/bin/env python3
"""Sample the two uncached release builds on Linux; keep profiling out of timed runs."""

import bisect
import collections
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from bench_milestone5 import ROOT, detect_cpu, detect_host_abi, git_state


def category(symbol):
    module = symbol.partition('.')[0]
    if module in ('ir_regalloc', 'regalloc_policy'):
        return 'register_allocation'
    if module in ('lexer', 'parser', 'hlex', 'sema', 'expr', 'core', 'core_decl', 'core_abi'):
        return 'parsing_and_symbols'
    if module.startswith(('direct_', 'emit_', 'ext', 'ir_', 'verify_core')) or module == 'emit':
        return 'lowering_and_ir_checks'
    if module.startswith(('x86_', 'a64_')):
        return 'encoding'
    if module in ('core_emit', 'core_gc', 'core_opt', 'linkplan'):
        return 'layout_and_emission'
    if symbol.startswith(('sys.read', 'sys.open', 'interop.load', 'sys.path')):
        return 'source_loading'
    if symbol.startswith(('sys.write', 'sys.close')):
        return 'output_io'
    if module == 'blake3':
        return 'hashing'
    return 'other'


def profile(directory):
    target = detect_host_abi()
    compiler = Path(ROOT) / 'sapphire'
    build = [str(compiler), 'build', '-t', target, '--no-cache']
    symbols, image = directory / 'symbols', directory / 'image'
    subprocess.run([*build, '--map', symbols, 'src/sapphire.asm', '-o', image], check=True)
    binary = compiler.read_bytes()
    if image.read_bytes() != binary:
        raise ValueError('profile map must be from an identical self-build')
    entries = sorted((int(address, 16), name) for address, name in
                     (line.split() for line in symbols.read_text().splitlines() if line.startswith('0x')))
    addresses, names = zip(*entries)
    report = {**git_state(), 'cpu': detect_cpu(), 'target': target,
              'compiler_sha256': hashlib.sha256(binary).hexdigest(), 'profiles': {}}
    for workload, flags in [('glyf_clean', ['--prune', 'tools/glyf/main.asm']),
                            ('compiler_self_build', ['--no-legacy-hydro-text', 'src/sapphire.asm'])]:
        data = directory / workload
        command = [*build, *flags, '-o', image]
        subprocess.run(['perf', 'record', '-q', '-o', data, '-e', 'cycles:u', '-c', '100003',
                        '--', *command], check=True)
        ips = subprocess.check_output(['perf', 'script', '-i', data, '-F', 'ip']).split()
        hits = collections.Counter()
        for item in ips:
            pc = int(item, 16)
            if addresses[0] <= pc < addresses[0] + len(binary):
                hits[names[bisect.bisect_right(addresses, pc) - 1]] += 1
        if not hits:
            raise ValueError('no samples inside compiler image')
        phases = collections.Counter()
        for symbol, count in hits.items():
            phases[category(symbol)] += count
        report['profiles'][workload] = {'mapped_samples': hits.total(), 'unmapped': len(ips) - hits.total(),
                                        'phase_samples': phases, 'hottest': hits.most_common(20)}
    return report


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as work:
        print(json.dumps(profile(Path(work)), indent=2))
