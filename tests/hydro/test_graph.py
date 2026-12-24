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


with tempfile.TemporaryDirectory() as directory:
    for abi in ('sysv_x64', 'aapcs64'):
        graph(Path(directory), abi)
