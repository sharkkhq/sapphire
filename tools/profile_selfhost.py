"""Linux x86-64: gdb -nx -batch-silent -ex 'source tools/profile_selfhost.py'.

Observe compiler-owned arrays outside the timed runs. Set SAPPHIRE_FORCE_COPY=1
for a second run that exercises relocation without kernel remapping.
"""

from collections import Counter, defaultdict
import json
import os
from pathlib import Path
import subprocess
import tempfile

import gdb


def register(name):
    return int(gdb.parse_and_eval('$' + name))


def word(address):
    return int.from_bytes(gdb.selected_inferior().read_memory(address, 8), 'little')


def profile(directory):
    binary = directory / 'stage1'
    output = directory / 'stage2'
    symbols = directory / 'symbols'
    build = ['build', '-t', 'sysv_x64', 'src/sapphire.asm', '-o']
    subprocess.run(['./sapphire', *build, binary, '--map', symbols], check=True)
    binary.chmod(0o700)
    addresses = {name: int(address, 16) for address, name in
                 (line.split() for line in symbols.read_text().splitlines() if line.startswith('0x'))}
    fields = ['ST_STMT_LEN', 'ST_REG_LEN', 'ST_REGIONS', 'RG_SIZE', 'RG_STMT_LEN',
              'ST_PCHK_LEN', 'SN_SIZE', 'ST_SYM_LEN', 'SM_SIZE']
    layout = 'include once "src/state.asm" as st\nqword ' + ', '.join('st.' + f for f in fields) + '\n'
    subprocess.run(['./sapphire', 'build', '-t', 'sysv_x64', '-', '-o', output],
                   input=layout, text=True, check=True)
    raw = output.read_bytes()
    output.unlink()
    offsets = {key: int.from_bytes(raw[i*8:i*8+8], 'little') for i, key in enumerate(fields)}
    gdb.execute('set confirm off')
    gdb.execute('set disable-randomization off')
    gdb.execute(f'file {binary}')
    hooks = ['storage.grow_array', 'storage.release_array', 'vm.remap',
             'ext.validate_port_checks', 'sys.write_file']
    for name in hooks:
        gdb.Breakpoint(f'*{addresses[name]}', internal=True).silent = True
    force = os.environ.get('SAPPHIRE_FORCE_COPY') == '1'
    stats = defaultdict(Counter)
    phases = {}
    arrays = {}
    pending = None
    gdb.execute('run ' + ' '.join(build) + f' {output}', to_string=True)
    while gdb.selected_inferior().pid:
        pc = register('pc')
        if pending and pc == pending[0]:
            _, family, old, stride = pending
            size = register('rdx') * stride
            arrays[register('rax')] = (family, size)
            entry = stats[family]
            entry['capacity_bytes'] += size - old
            entry['peak_capacity_bytes'] = max(entry['peak_capacity_bytes'], entry['capacity_bytes'])
            pending = None
        elif pc == addresses['storage.grow_array']:
            data, stride = register('rdi'), register('rdx')
            old = register('rsi') * stride
            site = word(register('rsp'))
            caller = max((addr, name) for name, addr in addresses.items() if addr < site)[1]
            if data:
                family, previous = arrays.pop(data)
                assert previous == old
            else:
                if caller == 'core_emit.assemble_file':
                    family = 'symbols' if stride == offsets['SM_SIZE'] else 'flat'
                else:
                    family = {'core.add_stmt_region': 'regions', 'ext.record_port_check': 'checks', 'ext_native.record_port_check': 'checks'}[caller]
            entry = stats[family]
            entry.setdefault('copied_bytes', 0)
            entry.setdefault('retired_bytes', 0)
            entry['growths'] += 1
            entry['requested_bytes'] += register('rcx') * stride
            entry['stride'] = stride
            pending = (site, family, old, stride)
            gdb.Breakpoint(f'*{site}', internal=True, temporary=True).silent = True
        elif pc == addresses['storage.release_array']:
            size = register('rsi') * register('rdx')
            if pending:
                stats[pending[1]]['copied_bytes'] += size
            elif size:
                family, previous = arrays.pop(register('rdi'))
                assert size == previous
                stats[family]['capacity_bytes'] -= size
                stats[family]['retired_bytes'] += size
        elif pc == addresses['vm.remap']:
            if force:
                gdb.execute('return (long)0', to_string=True)
        elif pc in (addresses['ext.validate_port_checks'], addresses['sys.write_file']):
            state = register('r15')
            regions = word(state + offsets['ST_REGIONS'])
            region_count = word(state + offsets['ST_REG_LEN'])
            phase = 'parsed' if pc == addresses['ext.validate_port_checks'] else 'writing'
            status = Path(f'/proc/{gdb.selected_inferior().pid}/status').read_text().splitlines()
            phases[phase] = {
                'rss_kib': next(int(s.split()[1]) for s in status if s.startswith('VmRSS:')),
                'flat_bytes': word(state + offsets['ST_STMT_LEN']) * offsets['SN_SIZE'],
                'region_bytes': sum(word(regions + i * offsets['RG_SIZE'] + offsets['RG_STMT_LEN'])
                                    for i in range(region_count)) * offsets['SN_SIZE'],
                'check_bytes': word(state + offsets['ST_PCHK_LEN']) * stats['checks']['stride'],
                'symbol_bytes': word(state + offsets['ST_SYM_LEN']) * offsets['SM_SIZE'],
            }
        else:
            raise RuntimeError(f'unexpected stop at {pc:#x}')
        gdb.execute('continue', to_string=True)
    if pending or len(phases) != 2 or binary.read_bytes() != output.read_bytes():
        raise RuntimeError('incomplete profile or bootstrap mismatch')
    if force and not stats['flat']['copied_bytes']:
        raise RuntimeError('forced relocation did not exercise the flat statement stream')
    # Bypass GDB's console stream so -batch-silent leaves only JSON on stdout.
    with os.fdopen(1, 'w', closefd=False) as stream:
        json.dump({'forced_copy': force, 'arrays': stats, 'phases': phases}, stream, indent=2)
        stream.write('\n')


with tempfile.TemporaryDirectory() as work:
    profile(Path(work))
