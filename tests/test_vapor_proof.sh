#!/usr/bin/env bash
# Requires a VAPOR checkout, never a solver executable.
set -euo pipefail
ulimit -c 0
root=$(cd "$(dirname "$0")/.." && pwd)
work="$root/.vapor-proof-$$-$RANDOM"
mkdir -m 700 "$work"
trap 'rm -rf -- "$work"' EXIT
cd "$root"
bash tools/sync_unown_snapshot.sh --check
python3 -I - "${SAPPHIRE:-$root/sapphire}" "${VAPOR_DIR:-$root/../vapor}/vapor" "$work" <<'PY'
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tomllib

pin = tomllib.loads(Path('third_party/unown/UPSTREAM.toml').read_text())
solver = f"unown-embedded ({pin['upstream']['short_commit']})"
sapphire, source, work = map(Path, sys.argv[1:])
sapphire = sapphire.resolve(strict=True)
if not source.is_dir():
    sys.exit(f"Missing {source}; set VAPOR_DIR to the VAPOR checkout")
empty = work / 'empty'
empty.mkdir()
env = dict(os.environ, PATH=str(empty))
for key in ('SAPPHIRE_SOLVER', 'SAPPHIRE_CROSS_CHECK'):
    env.pop(key, None)

# Keep whole source modules and their ABI contracts; never edit the checkout.
modules = work / 'vapor'
modules.mkdir()
for path in source.glob('*.asm'):
    shutil.copyfile(path, modules / path.name)


def annotate(path, contracts):
    text = path.read_text()
    for name, clauses in contracts.items():
        # Strengthen every architecture variant, preserving the existing ABI clauses.
        def strengthen(match):
            header, *body = match.group().splitlines()
            assert header.partition('//')[0].split() == ['contract', name], header
            for line in body:
                fields = line.partition('//')[0].split()
                if fields and fields[0] not in ('inputs', 'outputs', 'clobbers', 'stack_net'):
                    sys.exit(f'{path}:{name}: unexpected incoming contract clause: {line.strip()}')
            return match.group() + clauses.rstrip()

        pattern = rf'(?ms)^[ \t]*contract[ \t]+{name}\b[^\n]*\n.*?(?=\n[ \t]*end\b)'
        text, count = re.subn(pattern, strengthen, text)
        assert count in (1, 2), (path, name)
    path.write_text(text)


def classifier(first, last):
    return f'''
	requires abi.arg0 <=u 4294967295
	ensures (old(abi.arg0) >=u {first} && old(abi.arg0) <=u {last}) ==> (abi.ret0 == 1)
	ensures (old(abi.arg0) <u {first} || old(abi.arg0) >u {last}) ==> (abi.ret0 == 0)
'''


types = modules / 'types.asm'
engine = modules / 'engine.asm'
type_contracts = {
    'sat_add_u64': '''
	ensures abi.ret0 >=u old(abi.arg0) && abi.ret0 >=u old(abi.arg1)
	ensures no_uadd_ovf(old(abi.arg0), old(abi.arg1)) ==> (abi.ret0 == old(abi.arg0) + old(abi.arg1))
	ensures (old(abi.arg0) + old(abi.arg1) <u old(abi.arg0)) ==> (abi.ret0 == 18446744073709551615)
''',
    'move_is_cause': classifier(1, 12),
    'move_is_cure': classifier(101, 106),
}
# The event queue orders by deliver_at_ns, then tie_seq, with strict ties.
engine_contracts = {
    'event_less': '''
	requires no_uadd_ovf(abi.arg0, 16) && no_uadd_ovf(abi.arg1, 16)
	reads abi.arg0, 16
	reads abi.arg1, 16
	ensures abi.ret0 <=u 1
	ensures (old(mem64[abi.arg0]) <u old(mem64[abi.arg1])) ==> (abi.ret0 == 1)
	ensures (old(mem64[abi.arg0]) >u old(mem64[abi.arg1])) ==> (abi.ret0 == 0)
	ensures ((old(mem64[abi.arg0]) == old(mem64[abi.arg1])) && (old(mem64[abi.arg0 + 8]) <u old(mem64[abi.arg1 + 8]))) ==> (abi.ret0 == 1)
	ensures ((old(mem64[abi.arg0]) == old(mem64[abi.arg1])) && (old(mem64[abi.arg0 + 8]) >=u old(mem64[abi.arg1 + 8]))) ==> (abi.ret0 == 0)
''',
    'engine_set_step_dt': '''
	requires no_uadd_ovf(abi.arg0, 88)
	writes abi.arg0, 88
	ensures mem64[old(abi.arg0) + VaporEngine.step_dt_ns] >u 0
	ensures (old(abi.arg1) == 0) ==> (mem64[old(abi.arg0) + VaporEngine.step_dt_ns] == 1000000)
	ensures (old(abi.arg1) != 0) ==> (mem64[old(abi.arg0) + VaporEngine.step_dt_ns] == old(abi.arg1))
''',
}
with engine.open('a') as stream:
    stream.write('\nassert vt.VaporEvent.deliver_at_ns == 0\nassert vt.VaporEvent.tie_seq == 8\n')
annotate(types, type_contracts)
annotate(engine, engine_contracts)


def prove(path, target, names, witness=None):
    cmd = [sapphire, 'prove', '--no-cache', '--json', '--check-unemitted', '--check-mem',
           '--target', target, '-I', work, '--only', ','.join(names)]
    negative = witness is not None
    if negative:
        cmd.extend(['--emit-vapor', witness])
    result = subprocess.run([*cmd, path], env=env, stdout=subprocess.PIPE, text=True, timeout=60)
    assert result.returncode == int(negative), result
    report = json.loads(result.stdout)
    assert report['target'] == target and report['ok'] is (not negative), report
    assert report['summary'] == dict(proven=0 if negative else len(names), violated=int(negative),
                                     unproven=0, bounded=0, trusted=0), report
    rows = report['routines']
    assert sorted(row['symbol'] for row in rows) == sorted(names), report
    for row in rows:
        assert row['target'] == target and Path(row['file']) == path, row
        assert row['solver'] == solver, row
        assert row['assumes'] == row['bound'] == 0, row
        assert row['status'] == ('violated' if negative else 'proven'), row
        assert row['boundary'] == ('violated' if negative else 'complete'), row
    print(target, rows[0]['solver'], rows[0]['status'], ', '.join(names), flush=True)
    return rows


targets = {'sysv_x64': ('r7', 'r6'), 'aapcs64': ('r0', 'r1')}
for target in targets:
    prove(types, target, type_contracts)
    prove(engine, target, engine_contracts)

# Change one executable line per copy, leaving the strengthened contracts intact.
mutations = {
    'sat_add_u64': (types, 'if r_s0 >u t0 then', 'if r_s0 <u t0 then'),
    'move_is_cause': (types, 't1 = 12', 't1 = 11'),
    'move_is_cure': (types, 't1 = 101', 't1 = 102'),
    'event_less': (engine, 't1 = mem64[r_s6 + 8]', 't1 = mem64[r_s5 + 8]'),
    'engine_set_step_dt': (engine, 'movi @t0, 1000000', 'movi @t0, 1000001'),
}
assert mutations.keys() == type_contracts.keys() | engine_contracts.keys()
for name, (path, original, replacement) in mutations.items():
    text = path.read_text()
    start = text.index(f'\n{name}:\n')
    end = text.index('\n\n', start)
    body, count = re.subn(rf'(?m)^([ \t]+){re.escape(original)}$', rf'\g<1>{replacement}', text[start:end])
    assert count == 1, name
    mutant = modules / f'mutant_{name}.asm'
    mutant.write_text(text[:start] + body + text[end:])
    for target, registers in targets.items():
        witness = work / f'{target}-{name}.vapor'
        row, = prove(mutant, target, [name], witness)
        assert json.loads(witness.read_text()) == row and row['witness'], row
        assert row['detail'] == 'ensures postcondition violated' and row['fail_insn'] == 'ret', row
        assert row['fail_offset'] >= 0 and row['obligation'], row
        arg0 = int(row['inputs'][registers[0]], 0)
        if name == 'sat_add_u64':
            assert row['obligation'].startswith('abi.ret0>=u'), row
            arg1 = int(row['inputs'][registers[1]], 0)
            limit = (1 << 64) - 1
            assert 0 <= arg0 <= limit and 0 <= arg1 <= limit and arg0 + arg1 > limit, row
            if target == 'sysv_x64':
                a, b = arg0, arg1
        elif name == 'move_is_cause':
            assert arg0 == 12, row
        elif name == 'move_is_cure':
            assert arg0 == 101, row
        elif name == 'event_less':
            assert 'old(mem64[abi.arg0+' in row['obligation'] and '<u' in row['obligation'], row
        elif name == 'engine_set_step_dt':
            assert int(row['inputs'][registers[1]], 0) == 0, row

wrapped = (a + b) & limit
assert wrapped < a and wrapped < b
print(f'Replayed overflow: {a} + {b} wraps to {wrapped} instead of {limit}')

# Execute both emitted implementations with the model on native Linux x86-64.
if platform.system() == 'Linux' and platform.machine() == 'x86_64':
    harness = modules / 'replay.asm'
    harness.write_text(f'''import "std/elf64_exe.asm" as elf
import "types.asm" as original
import "mutant_sat_add_u64.asm" as mutant
org 0x400000
emit elf.wx(entry=_start, text_end=image_end, mem_end=image_end)
_start:
	mov rdi, {a}
	mov rsi, {b}
	call original.sat_add_u64
	cmp rax, -1
	jne .bad
	mov rdi, {a}
	mov rsi, {b}
	call mutant.sat_add_u64
	mov rdx, {wrapped}
	cmp rax, rdx
	jne .bad
	xor edi, edi
	jmp .exit
.bad:
	mov edi, 1
.exit:
	mov eax, 60
	syscall
emit original.text
emit mutant.text
align 4096
image_end:
''')
    binary = work / 'replay'
    subprocess.run([sapphire, 'build', '--target', 'sysv_x64', '--no-cache', harness, '-o', binary],
                   env=env, check=True, timeout=60)
    binary.chmod(0o700)
    subprocess.run([binary], check=True, timeout=5)
    print('Native VAPOR replay matched the original and mutant results')
PY
