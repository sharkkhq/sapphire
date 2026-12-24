"""Compiler-owned graph, incremental publication and host-root regressions."""
import json
import os
from pathlib import Path
import platform
import subprocess
import tempfile


HYDRO = Path(os.environ.get('HYDRO', './hydro')).resolve()
SAPPHIRE = Path(os.environ.get('SAPPHIRE', './sapphire')).resolve()


def run(*args, success=True):
    result = subprocess.run(args, capture_output=True, text=True)
    assert (result.returncode == 0) == success, (args, result.stderr)
    return result.stderr


def write(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body)


def modules(plan):
    data = json.loads(plan.read_bytes())
    assert data['version'] == 1 and data['kind'] == 'graph'
    return {Path(m['source']): Path(m['output']) for m in data['modules'] if 'output' in m}


def artifacts(plan):
    return {source: path.read_bytes() for source, path in modules(plan).items()}


def graph(root, target):
    src = root / 'src'
    main = src / 'main.hydro'
    leaf = src / 'leaf.hydro'
    left = src / 'left' / 'lib.hydro'
    right = src / 'right' / 'lib.hydro'
    extra = src / 'private.hydro'
    out = root / 'build' / target
    plan = out / 'graph.json'
    write(leaf, 'region text\nexport noinline function value(): i64\n return 20\nend\nend\n')
    for branch in (left, right):
        write(branch, 'import "../leaf.hydro" as leaf\nregion text\n'
                      'export noinline function part(): i64\n return leaf.value()\nend\nend\n')
    write(main, '''import "left/lib.hydro" as left
import "right/lib.hydro" as right
region text
export function main(argc: u64, argv: **const u8, envp: **const u8): i64
    if argc ~= 2 then
        return 1
    end
    if argv[1][0] ~= 120 then
        return 2
    end
    return left.part() + right.part()
end
end
''')
    command = [HYDRO, 'compile', main, '--graph', '--out-dir', out, '--plan', plan,
               '-t', target, '--reproducible', '--explain']
    assert 'compiled 4, reused 0' in run(*command)
    initial = plan.read_bytes()
    outputs = modules(plan)
    assert set(outputs) == {main, left, right, leaf} and len(set(outputs.values())) == 4
    assert outputs[main] == out / 'main.asm' and not list(src.rglob('*.asm'))
    assert 'compiled 0, reused 4' in run(*command)
    assert initial == plan.read_bytes()
    for collision in (left, outputs[right], Path(str(outputs[leaf]) + '.key')):
        original = collision.read_bytes()
        run(HYDRO, 'compile', main, '--graph', '--out-dir', out, '--plan', collision, success=False)
        assert collision.read_bytes() == original
    alias = root / f'alias-{target}'
    alias.symlink_to(out, target_is_directory=True)
    error = run(HYDRO, 'build', main, '-t', target, '--out-dir', out, '-o', out / 'binary',
                '--plan', alias / 'binary', success=False)
    assert 'collision' in error and not (out / 'binary').exists(), error
    write(extra, leaf.read_text().replace('20', '22'))
    write(left, left.read_text().replace('../leaf.hydro', '../private.hydro'))
    assert 'compiled 3, reused 2' in run(*command)
    stamp = extra.stat()
    write(extra, extra.read_text().replace('22', '23'))
    os.utime(extra, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
    assert 'compiled 3, reused 2' in run(*command)
    warm = artifacts(plan)
    assert 'compiled 5, reused 0' in run(*command, '--no-cache')
    assert warm == artifacts(plan)
    outputs[left].write_bytes(b'partial')
    assert 'compiled 1, reused 4' in run(*command)
    assert warm == artifacts(plan)
    children = [subprocess.Popen(command, stderr=subprocess.PIPE) for _ in range(3)]
    for child in children:
        stderr = child.communicate()[1]
        assert child.returncode == 0, stderr
    assert warm == artifacts(plan)
    good = extra.read_text()
    write(extra, good.replace('23', 'unknown_name'))
    error = run(*command, success=False)
    assert 'private.hydro' in error and 'main.hydro' in error, error
    assert warm == artifacts(plan)
    write(extra, good)
    host = out / 'manual.asm'
    emits = []
    imports = []
    for index, path in enumerate(modules(plan).values()):
        imports.append(f'import "{path.name}" as unit{index}')
        emits.append(f'emit unit{index}.text')
    write(host, 'import "std/host_exe.asm" as host\n' + '\n'.join(imports) + '''
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=unit0.main)
''' + '\n'.join(emits) + '\ntext_end:\nalign host.PAGE_SIZE\nmem_end:\nemit host.footer\n')
    binary = out / 'manual'
    run(SAPPHIRE, 'build', host, '-t', target, '-o', binary)
    binary.chmod(0o755)
    machine = 'x86_64' if target == 'sysv_x64' else 'aarch64'
    runner = [] if platform.machine() == machine else [f'qemu-{machine}']
    assert subprocess.run([*runner, binary, 'x']).returncode == 43


def check_shadow_contract(root):
    src = root / 'shadow'
    out = root / 'portable'
    write(src / 'entry.hydro', '''import "facade.asm" as lib
region text
	export function start(): u64
		return lib.value()
	end
end
''')
    write(src / 'facade.asm', '''if_abi linux
	import "linux.asm" as impl
	alias value = impl.value
elseif_abi darwin
	import "darwin.asm" as impl
	alias value = impl.value
end
''')
    tight = '''// hydro: function value(): u64
contract value
	inputs none
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_net 0
end
'''
    write(src / 'linux.asm', tight)
    write(src / 'darwin.asm', tight)
    command = [HYDRO, 'compile', src / 'entry.hydro', '--graph', '--out-dir', out]
    run(*command)
    assert 'abi.volatile, flags' not in (out / 'main.asm').read_text()
    write(src / 'darwin.asm', tight.replace('abi.ret0, flags', 'abi.volatile, flags'))
    assert 'compiled 1, reused 0' in run(*command)
    assert 'abi.volatile, flags' in (out / 'main.asm').read_text()
    assert 'compiled 1, reused 0' in run(*command, '-t', 'sysv_x64')
    assert 'abi.volatile, flags' not in (out / 'main.asm').read_text()


def check_output_paths(root):
    src = root / 'written'
    tree = root / 'nested' / 'physical'
    tree.mkdir(parents=True)
    alias = root / 'link'
    alias.symlink_to(tree, target_is_directory=True)
    write(src / 'entry.hydro', '''import "lib.asm" as lib
region text
	export function answer(): i64
		return lib.value()
	end
end
''')
    write(src / 'lib.asm', '''// hydro: function value(): i64
contract value
	inputs none
	outputs abi.ret0
	clobbers flags
	stack_net 0
end
region text
value:
	do
		let result @ abi.ret0
		result = 42
		ret
	end
end
''')
    command = [HYDRO, 'compile', src / 'entry.hydro', '--graph', '--out-dir', f'{alias}//', '-t', 'sysv_x64']
    run(*command, '--plan', tree, success=False)
    assert not (tree / 'main.asm').exists()
    plan = root / 'written.json'
    run(*command, '--plan', plan)
    assert json.loads(plan.read_bytes())['modules'][0]['output'] == str(alias / 'main.asm')
    write(tree / 'manual.asm', '''import "main.asm" as app
import "../../written/lib.asm" as lib
emit app.text
emit lib.text
''')
    run(SAPPHIRE, 'build', tree / 'manual.asm', '-t', 'sysv_x64', '-o', tree / 'assembled')


def check_inputs(root):
    src = root / 'project'
    lib = src / 'main.asm'
    main = src / 'entry.hydro'
    write(lib, '// handwritten module\n')
    write(main, 'import "main.asm" as handwritten\n')
    error = run(HYDRO, 'compile', main, '--graph', '--out-dir', src, success=False)
    assert 'collision' in error and lib.read_text() == '// handwritten module\n', error
    for signature in ('', 'function main(): i64', 'export function main(): i64',
                      'export function main(n: u64, a: **u8, e: **const u8): i64'):
        write(main, f'region text\n{signature}\n return 1\nend\nend\n' if signature else 'export const n: u64 = 1\n')
        error = run(HYDRO, 'build', main, '-t', 'sysv_x64', '-o', root / 'invalid', success=False)
        assert 'expected export function main' in error and not (root / 'invalid').exists(), error
    write(main, 'import "loop.hydro" as other\n')
    write(src / 'loop.hydro', 'import "entry.hydro" as again\n')
    error = run(HYDRO, 'compile', main, '--graph', '--out-dir', root / 'cycle', success=False)
    assert 'cycl' in error and not (root / 'cycle/main.asm').exists(), error


with tempfile.TemporaryDirectory() as directory:
    check_inputs(Path(directory))
    check_shadow_contract(Path(directory))
    check_output_paths(Path(directory))
    for abi in ('sysv_x64', 'aapcs64'):
        graph(Path(directory), abi)
