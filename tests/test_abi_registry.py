"""Cross-check the public ABI registry against parser, encoder and checker behavior."""

import itertools
import json
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SAP = os.environ.get('SAPPHIRE', str(ROOT / 'sapphire'))


def run(*args, succeeds=True):
    result = subprocess.run([SAP, *args], cwd=ROOT, text=True, capture_output=True)
    text = result.stdout + result.stderr
    assert result.returncode >= 0, (args, result.returncode, text)
    assert (result.returncode == 0) == succeeds, (args, result.returncode, text)
    return text


def check_registry(tmp):
    profiles = json.loads(run('inspect', 'abi', '--json'))['abis']
    names = [p['abi'] for p in profiles]
    assert len(set(names)) == len(names)
    all_targets = ','.join(names)
    assert json.loads(run('inspect', 'abi', '-t', all_targets, '--json'))['abis'] == profiles
    source = tmp / 'profile.asm'
    binary = tmp / 'profile.bin'
    for p in profiles:
        target = p['abi']
        width, obj = p['pointer_size'], p['object_format']
        assert p['saved_gp'] & p['volatile_gp'] == 0
        assert len([r for r in p['roles'] if r.startswith('arg')]) == p['max_gp_args']
        assert len([r for r in p['roles'] if r[0] == 's']) == p['saved_gp'].bit_count()
        predicates = {
            'windows': obj == 'coff', 'win64': obj == 'coff' and width == 8,
            'linux': obj == 'elf', 'sysv': obj == 'elf', 'darwin': obj == 'macho',
            'ilp32': width == 4, 'lp64': p['long_size'] == 8,
            'llp64': width == 8 and p['long_size'] == 4,
            **{name: name == target for name in names},
        }
        checks = ''.join(f'if_abi {tag}\n\tbyte 1\nelse\n\tbyte 0\nend\n' for tag in predicates)
        code = f'''if_arch {p['arch']}
	byte abi.PTR_SIZE, abi.LONG_SIZE, abi.INT_ARGS, abi.FP_ARGS, abi.STACK_ALIGN, abi.RED_ZONE, abi.SHADOW_SIZE, abi.SRET_POP
end
{checks}'''
        if p['arch'].startswith('x86'):
            code += f'bits {64 if width == 4 else 32}\n'
        code += '''struct Sizes, layout=c
	address: ptr
	size: usize
	offset: isize
	value: c_long
end
assert Sizes.value == 3 * abi.PTR_SIZE
struct Wide, layout=c
	tag: u8
	value: f64
end
byte Wide.value, Wide.SIZE
'''
        source.write_text(code)
        run('build', '-t', target, source, '-o', binary)
        fields = ('pointer_size', 'long_size', 'max_gp_args', 'fp_args', 'stack_align', 'red_zone', 'shadow_space', 'sret_pop')
        alignment = 4 if target == 'sysv_x86' else 8
        assert p['wide_align'] == alignment
        assert p['sret_pop'] == (4 if target == 'sysv_x86' else 0)
        expected = bytes([*(p[key] for key in fields), *predicates.values(), alignment, alignment + 8])
        assert binary.read_bytes() == expected, (target, binary.read_bytes(), expected)
    print(f'PASS: registry, target selection, ABI predicates and C layout for {len(profiles)} profiles')


def check_i386(tmp):
    source = tmp / 'contract.asm'
    binary = tmp / 'sample.o'
    for target in ('win32_x86', 'sysv_x86'):
        def check(body, good, args=4, peak=8):
            source.write_text(f'''contract sample
	stack_args {args}
	clobbers abi.volatile_gp, flags
	stack_max {peak}
	stack_net 0
end
sample:
	{body}
	ret
''')
            text = run('check', '--contracts', '-t', target, source, succeeds=good)
            assert ('[PROVEN  ]' in text) == good, (target, body, text)
            if not good:
                assert '[VIOLATED]' in text or '[UNPROVEN]' in text, (target, body, text)

        # Vary register, slot order, and the byte overwritten in a saved value.
        for a, b in itertools.permutations(('ebx', 'ebp', 'esi', 'edi'), 2):
            prologue = f'push {a}\n\tpush {b}\n\tmov {a}, 1\n\tmov {b}, 2\n\t'
            restore = f'pop {b}\n\tpop {a}'
            check(prologue + 'mov eax, [esp + 12]\n\t' + restore, True)
            check(prologue + f'pop {a}\n\tpop {b}', False)
            check(prologue + 'mov eax, [esp + 16]\n\t' + restore, False)
            for offset in range(8):
                check(prologue + f'mov byte [esp + {offset}], 0\n\t' + restore, False)
        check('push ebx\n\tmov ebx, 9\n\tpop ebx', True, peak=4)
        check('push ebx\n\tpop ebx', False, peak=3)
        check('sub esp, 4\n\tmov [esp], ebx\n\tmov ebx, 1\n\tmov ebx, [esp]\n\tadd esp, 4', True)
        check('push eax\n\tmov [esp + 2], eax\n\tpop eax', False)
        check('cmp dword [esp + 4], 0', True)
        check('mov al, [esp + 7]', True)
        check('mov ax, [esp + 7]', False)
        for reg in ('rax', 'r8d', 'xmm8', 'spl'):
            source.write_text(f'contract sample\n\tclobbers {reg}\nend\nsample:\n\tret\n')
            assert 'register' in run('check', '--contracts', '-t', target, source, succeeds=False)
        source.write_text('contract sample\n\tstack_args 0\n\tstack_net 0\nend\nsample:\n\tmov ebx, 7\n\tret\n')
        before = source.read_bytes()
        run('fix', '--fix-contracts', '--write', '-t', target, source, succeeds=False)
        assert source.read_bytes() == before, 'fix weakened a C boundary'
        for args in ('-4', '3', '4294967296'):
            source.write_text(f'contract sample\n\tstack_args {args}\nend\nsample:\n\tret\n')
            assert 'stack_args' in run('check', '-t', target, source, succeeds=False)
        source.write_text('region text\nentry:\n\tret\nend\n')
        assert '64-bit' in run('check', '-t', target, '--prove', source, succeeds=False)
        assert 'stack_args' in run('new', 'routine', 'sample', '-t', target, succeeds=False)
        for fmt in ('exe', 'exe-lib'):
            assert 'EXE1 requires' in run('build', '-t', target, '--emit', fmt, source, '-o', binary, succeeds=False)
        source.write_text('bits 64\nregion text\nentry:\n\tret\nend\n')
        run('build', '--emit', 'obj', '-t', target, source, '-o', binary, succeeds=False)
        source.write_text('extern other\nalias missing = other\nexport missing\n')
        assert 'alias' in run('build', '--emit', 'obj', '-t', target, source, '-o', binary, succeeds=False)
        for addend, valid in [('+ 0xffffffff', True), ('- 2147483648', True),
                              ('+ 0x100000000', False), ('- 2147483649', False)]:
            source.write_text(f'extern other\nregion data\n\tdword other {addend}\nend\n')
            run('build', '--emit', 'obj', '-t', target, source, '-o', binary, succeeds=valid)
    print('PASS: i386 saved-slot mutations, argument bounds and unsupported-mode diagnostics')


with tempfile.TemporaryDirectory() as folder:
    check_registry(Path(folder))
    check_i386(Path(folder))
