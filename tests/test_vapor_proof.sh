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
        pattern = rf'(?ms)^[ \t]*contract {name}\n.*?(?=\n[ \t]*end$)'
        text, count = re.subn(pattern, lambda m: m.group() + clauses.rstrip(), text)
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


for target in ('sysv_x64', 'aapcs64'):
    prove(types, target, type_contracts)
    prove(engine, target, engine_contracts)

# Invert only the saturation guard in a disposable copy, not the specification.
text = types.read_text()
start = text.index('\nsat_add_u64:\n')
end = text.index('\nsat_mul_u64:', start)
body = text[start:end]
assert body.count(' >u ') == 1
mutant = modules / 'mutant.asm'
mutant.write_text(text[:start] + body.replace(' >u ', ' <u ') + text[end:])
witness = work / 'wrap.vapor'
row, = prove(mutant, 'sysv_x64', ['sat_add_u64'], witness)
assert json.loads(witness.read_text()) == row and row['witness'], row
assert row['detail'] == 'ensures postcondition violated' and row['fail_insn'] == 'ret', row
assert row['fail_offset'] >= 0 and row['obligation'].startswith('abi.ret0>=u'), row
a, b = (int(row['inputs'][key], 0) for key in ('r7', 'r6'))
limit = (1 << 64) - 1
assert 0 <= a <= limit and 0 <= b <= limit and a + b > limit, row
wrapped = (a + b) & limit
assert wrapped < a and wrapped < b, row
print(f'Replayed overflow: {a} + {b} wraps to {wrapped} instead of {limit}')

# Execute both emitted implementations with the model on native Linux x86-64.
if platform.system() == 'Linux' and platform.machine() == 'x86_64':
    harness = modules / 'replay.asm'
    harness.write_text(f'''import "std/elf64_exe.asm" as elf
import "types.asm" as original
import "mutant.asm" as mutant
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
