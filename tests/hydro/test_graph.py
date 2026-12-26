"""Compiler-owned graph, incremental publication and host-root regressions."""
import json
import os
from pathlib import Path
import platform
import struct
import subprocess
import tempfile


HYDRO = Path(os.environ.get('HYDRO', './hydro')).resolve()
SAPPHIRE = Path(os.environ.get('SAPPHIRE', './sapphire')).resolve()


def run(*args, success=True, cwd=None):
    result = subprocess.run(args, capture_output=True, text=True, cwd=cwd)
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


def check_default_cache(root):
    target = 'sysv_x64' if platform.machine() == 'x86_64' else 'aapcs64'
    other = 'aapcs64' if target == 'sysv_x64' else 'sysv_x64'
    main = root / 'src/main.hydro'
    write(main, '''region text
export function main(argc: u64, argv: **const u8, envp: **const u8): i64
    return 42
end
end
''')
    plan = root / 'graph.json'
    command = [HYDRO, 'compile', main, '--graph', '-t', target, '--plan', plan]
    assert 'compiled 1, reused 0' in run(*command, cwd=root)
    output = modules(plan)[main]
    assert output.parent.parent == Path('.cache/hydro') / target
    run(HYDRO, 'compile', main, '--graph', '-t', other, cwd=root)
    sibling = root / 'other/main.hydro'
    write(sibling, main.read_text().replace('42', '43'))
    run(HYDRO, 'compile', sibling, '--graph', '-t', target, cwd=root)
    for name in ('app', 'renamed'):
        assert 'compiled 0, reused 1' in run(HYDRO, 'build', main, '-o', name, cwd=root)
        assert subprocess.run([root / name]).returncode == 42
    binary = root / 'app'
    command_build = [HYDRO, 'build', main, '-o', binary]
    expected = binary.read_bytes()
    binary.write_bytes(b'partial')
    run(*command_build, cwd=root)
    assert binary.read_bytes() == expected and os.access(binary, os.X_OK)
    # A new ABI-specific file can supersede a previously resolved input.
    variant = root / output.with_name(f'main_abi{target}.asm')
    write(variant, 'invalid_variant_directive\n')
    run(*command_build, cwd=root, success=False)
    assert binary.read_bytes() == expected
    variant.unlink()
    (root / output).unlink()
    assert 'compiled 1, reused 0' in run(*command, cwd=root)
    run(*command, '--out-dir', '', success=False, cwd=root)


def graph(root, target):
    src = root / 'src'
    main = src / 'main.hydro'
    leaf = src / 'leaf.hydro'
    left = src / 'left' / 'lib.hydro'
    right = src / 'right' / 'lib.hydro'
    extra = src / 'private.hydro'
    out = root / 'build' / target
    plan = out / 'graph.json'
    write(leaf, 'region text\n\texport noinline function value(): i64\n\t\treturn 20\n\tend\nend\n')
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
    log = run(*command)
    assert 'compiled 1, reused 4' in log and log.count('refreshed provenance:') == 2, log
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
    check_host(root / 'host-src', out, target, runner)
    check_entries(root / 'entries', out / 'entries', target, runner)


def check_entries(root, out, target, runner):
    main = root / 'project/app.hydro'
    lib = root / 'tools/public.hydro'
    write(main.parent / 'sapphire.toml', '[packages]\ntools = "../tools"\n')
    write(lib.parent / 'sapphire.toml', '[package]\nhydro = "public.hydro"\n')
    signature = '(argc: u64, argv: **const u8, envp: **const u8): i64'
    write(lib, f'''region text
	export function tool_main{signature}
		if argc ~= 2 then
			return 1
		end
		if argv[1][0] ~= 120 then
			return 2
		end
		return envp[0][2] as i64
	end
	export function internal_main{signature}
		return 9
	end
	export function wrong(): i64
		return 0
	end
end
''')
    write(main, f'''const if true then
	region text
		export from "tools" {{ tool_main, wrong }}
	end
end
region text
	export function other_main{signature}
		return 41
	end
	function hidden{signature}
		return 42
	end
end
''')
    plan, report, binary = out / 'graph.json', out / 'link.txt', out / 'app'
    command = [HYDRO, 'build', main, '-t', target, '--out-dir', out, '-o', binary,
               '--plan', plan, '--link-report', report]
    run(HYDRO, 'compile', main, '--graph', '-t', target, '--out-dir', out, '--plan', plan)
    outputs = modules(plan)
    assert set(outputs) == {main, lib}
    for flags in ([], ['--prune']):
        for entry, source in [('tool_main', lib), ('other_main', main)]:
            manual, reference = out / 'manual.asm', out / 'manual'
            write(manual, f'''import "std/host_exe.asm" as host
import "{outputs[source].name}" as unit
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=unit.{entry})
emit unit.text
text_end:
align host.PAGE_SIZE
mem_end:
emit host.footer
''')
            run(SAPPHIRE, 'build', manual, '-t', target, '-o', reference, *flags)
            reference.chmod(0o755)
            log = run(*command, '--entry', entry, *flags)
            assert 'compiled 0, reused 2' in log, log
            links = report.read_text()
            assert f'root app.{entry}\n' in links and modules(plan) == outputs, links
            assert f'({outputs[source]}) section=text' in links, links
            for args, marker, code in [([], 'A', 1), (['y'], 'A', 2), (['x'], 'A', 65), (['x'], 'B', 66)]:
                for exe in (reference, binary):
                    status = subprocess.run([*runner, exe, *args], env={'K': marker}).returncode
                    assert status == (code if source == lib else 41), (entry, exe, status)
    for entry, source in [('missing', main), ('hidden', main), ('internal_main', main), ('wrong', lib)]:
        error = run(*command, '--entry', entry, success=False)
        assert entry in error and source.name in error, error


def check_host(src, out, target, runner):
    main = src / 'main.hydro'
    lib = src / 'library.hydro'
    storage = src / 'storage.asm'
    write(storage, '''// hydro: function update(): i64
contract update
	inputs none
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_net 0
end
region text
update:
	do
		let result @ abi.ret0, dest @ abi.t0, temp @ abi.t1
		addr.near @dest, initialized
		result = mem64[dest]
		addr.near @dest, scratch
		temp = mem64[dest]
		result += temp
		mem64[dest] = result
		ret
	end
end
region data, align=8
initialized:
	qword 42
end
region bss, nobits, align=8
scratch:
	reserve u64[1]
end
''')
    write(lib, '''import "storage.asm" as storage
region text
	export noinline function answer(): i64
		return storage.update()
	end
end
''')
    write(main, '''import "library.hydro" as lib
region text
	export function main(argc: u64, argv: **const u8, envp: **const u8): i64
		local expected: *const u8 = "x"
		if argc ~= 2 then
			return 1
		end
		if argv[1][0] ~= expected[0] then
			return 2
		end
		return lib.answer()
	end
end
''')
    tree = out / 'cli'
    plan = tree / 'graph.json'
    run(HYDRO, 'compile', main, '--graph', '--out-dir', tree, '-t', target, '--plan', plan)
    manual = tree / 'explicit.asm'
    write(manual, f'''import "std/host_exe.asm" as host
import "main.asm" as app
import "{modules(plan)[lib].name}" as lib
import "{os.path.relpath(storage, tree)}" as storage
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit host.start_main(entry_fn=app.main)
emit app.text
emit lib.text
emit storage.text
emit app.rodata
text_end:
align host.PAGE_SIZE
data_start:
emit storage.data
data_end:
emit storage.bss
mem_end:
emit host.footer
''')
    for flags in ([], ['--prune']):
        reference = tree / 'explicit'
        run(SAPPHIRE, 'build', manual, '-t', target, '-o', reference, *flags)
        reference.chmod(0o755)
        for args, code in (([], 1), (['y'], 2), (['x'], 42)):
            assert subprocess.run([*runner, reference, *args]).returncode == code
        binary = tree / 'app'
        report = tree / 'link.txt'
        run(HYDRO, 'build', main, '-t', target, '-o', binary, '--out-dir', tree, '--plan', plan,
            '--link-report', report, *flags)
        assert (tree / 'host.asm').is_file() and 'main' in report.read_text()
        for args, code in (([], 1), (['y'], 2), (['x'], 42)):
            assert subprocess.run([*runner, binary, *args]).returncode == code
        data = binary.read_bytes()
        headers = [struct.unpack_from('<II6Q', data, 64 + i * 56) for i in range(3)]
        assert [header[1] for header in headers] == [5, 6, 6]
        assert headers[1][2] % 4096 == 0 and headers[1][5:7] == (8, 16)


def check_packages(root):
    project = root / 'project'
    out = root / 'package-build'
    main = project / 'src' / 'main.hydro'
    plan = out / 'graph.json'
    write(project / 'sapphire.toml', '[packages]\nleft = "../left"\nright = "../right"\n'
          '[bin.cli]\nentry = "src/host.asm"\n')
    write(main, '''import "left" as left
import "right" as right
region text
	export function main(argc: u64, argv: **const u8, envp: **const u8): i64
		local value: left.Value = { number = left.math.get() }
		return right.read(&value)
	end
end
''')
    for name, alias in (('left', 'common'), ('right', 'private_dep')):
        write(root / name / 'sapphire.toml', '[package]\nhydro = "src/public.hydro"\nsapphire = "src/api.asm"\n'
              f'[packages]\n{alias} = "../common"\n[bin.cli]\nentry = "src/api.asm"\n')
        write(root / name / 'src/api.asm', f'import "{alias}" as shared\nanswer = shared.number\n')
    write(root / 'left/src/public.hydro', '''export from "common" { Value }
export import "common" as math
''')
    write(root / 'right/src/public.hydro', 'export from "private_dep" { Value, read }\n')
    manifest = root / 'common/sapphire.toml'
    leaf = root / 'common/src/public.hydro'
    write(manifest, '[package]\nhydro = "src/public.hydro"\nsapphire = "src/api.asm"\n')
    write(root / 'common/src/api.asm', 'number = 42\n')
    write(project / 'src/host.asm', 'import "left" as left\nimport "right" as right\nbyte left.answer, right.answer\n')
    write(leaf, '''export struct Value
	number: i64
end
region text
	export noinline function get(): i64
		return 41
	end
	export noinline function read(value: *const Value): i64
		return value.number + 1
	end
end
''')
    for cwd in (project, main.parent):
        run(HYDRO, 'check', os.path.relpath(main, cwd), cwd=cwd)
        run(SAPPHIRE, 'build', os.path.relpath(project / 'src/host.asm', cwd), '-o', root / 'values', cwd=cwd)
        assert (root / 'values').read_bytes() == b'**'
    nested = main.parent.joinpath(*(['nested'] * 40))
    write(nested / 'consumer.hydro', main.read_text())
    run(HYDRO, 'check', 'consumer.hydro', cwd=nested)
    run(SAPPHIRE, 'build', os.path.relpath(project / 'src/host.asm', nested), '-o', root / 'deep', cwd=nested)
    assert (root / 'deep').read_bytes() == b'**'
    target = 'aapcs64' if platform.machine() == 'aarch64' else 'sysv_x64'
    command = [HYDRO, 'build', main, '-t', target, '-o', out / 'app', '--out-dir', out,
               '--plan', plan, '--reproducible']
    assert 'compiled 4, reused 0' in run(*command)
    assert len(modules(plan)) == 4 and leaf in modules(plan)
    assert str(manifest) in json.loads(plan.read_bytes())['manifests']
    original = manifest.read_bytes()
    run(HYDRO, 'compile', main, '--graph', '--out-dir', out, '--plan', manifest, success=False)
    assert manifest.read_bytes() == original
    assert subprocess.run([out / 'app']).returncode == 42
    compiled = main.read_text()
    for package in ('left', 'right'):
        asm = modules(plan)[root / package / 'src/public.hydro']
        compiled = compiled.replace(f'"{package}"', f'"{asm}"')
    write(out / 'consumer.hydro', compiled)
    run(HYDRO, 'check', out / 'consumer.hydro')
    assert 'compiled 0, reused 4' in run(*command)
    moved = leaf.with_name('moved.hydro')
    leaf.rename(moved)
    write(manifest, '[package]\nhydro = "src/moved.hydro"\nsapphire = "src/api.asm"\n')
    run(*command)
    assert leaf not in modules(plan) and moved in modules(plan)
    assert subprocess.run([out / 'app']).returncode == 42


def check_invalidation(root):
    leaf = root / 'shared.hydro'
    main = root / 'main.hydro'
    plan = root / 'build/graph.json'
    binary = root / 'app'
    branches = ['left', 'right', 'middle']
    for name in branches:
        write(root / f'{name}.hydro', '''import "shared.hydro" as shared
region text
	export noinline function part(): i64
		return shared.value()
	end
end
''')
    imports = ''.join(f'import "{name}.hydro" as {name}\n' for name in branches)
    total = ' + '.join(f'{name}.part()' for name in branches)
    write(main, imports + f'''region text
	export function main(argc: u64, argv: **const u8, envp: **const u8): i64
		return {total}
	end
end
''')
    command = [HYDRO, 'build', main, '-o', binary, '--out-dir', plan.parent, '--plan', plan]
    for modifier, expression, value in [('noinline', '11', 11), ('noinline', '12', 12),
                                        ('noinline', 'popcnt64(7) as i64', 3),
                                        ('inline', '13', 13), ('inline', '14', 14)]:
        write(leaf, f'region text\nexport {modifier} function value(): i64\n return {expression}\nend\nend\n')
        log = run(*command)
        if value == 12:
            assert 'compiled 1, reused 4' in log, log
        if value in (3, 14):
            assert 'compiled 5, reused 0' in log, log
        assert subprocess.run([binary]).returncode == len(branches) * value, log
        incremental = artifacts(plan), binary.read_bytes()
        assert 'compiled 0, reused 5' in run(*command)
        assert 'compiled 5, reused 0' in run(*command, '--no-cache')
        assert incremental == (artifacts(plan), binary.read_bytes()), log


def check_include_provenance(root):
    source = root / 'src/entry.hydro'
    lib = root / 'vendor/pkg/lib.hydro'
    out = root / 'out'
    write(source, 'import "../vendor/pkg/lib.hydro" as lib\nexport const result: u64 = lib.value\n')
    write(lib, 'export const value: u64 = 1\n')
    command = [HYDRO, 'compile', source, '--graph', '--out-dir', out]
    run(*command, '-I', lib.parent.parent, '-I', lib.parent)
    first = (out / 'main.asm').read_bytes()
    reordered = [*command, '-I', lib.parent, '-I', lib.parent.parent]
    run(*reordered)
    updated = (out / 'main.asm').read_bytes()
    run(*reordered, '--no-cache')
    assert first != updated == (out / 'main.asm').read_bytes()


def check_wide_exports(root):
    src = root / 'wide'
    names = [f'value{index}' for index in range(2600)]
    write(src / 'values.hydro', ''.join(f'export const {name}: u64 = 42\n' for name in names))
    write(src / 'public.hydro', 'export import "values.hydro" as shared\n')
    run(HYDRO, 'compile', src / 'public.hydro', '--graph', '--out-dir', src / 'build')
    lines = (src / 'build/main.asm').read_text().splitlines()
    assert {line for line in lines if line.startswith('alias ')} == {
        f'alias shared__{name} = shared.{name}' for name in names}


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


def check_shared_resolution(root):
    # 1. Package [package].entry + relative paths + re-exports + target variants + mixed .asm/.hydro
    app = root / 'app'
    pkg = root / 'pkg_ent'
    shared = root / 'shared'
    write(app / 'sapphire.toml', '[packages]\npkgent = "../pkg_ent"\n')
    write(pkg / 'sapphire.toml', '[package]\nentry = "src/entry.hydro"\n')
    write(shared / 'util.hydro', '''region text
\texport inline function add_base(x: i64): i64
\t\treturn x + 10
\tend
end
''')
    write(pkg / 'src/sub/leaf.asm', '''// hydro: function seven(): i64
contract seven
\tinputs none
\toutputs abi.ret0
\tclobbers abi.ret0, flags
\tstack_net 0
end
region text
seven:
\tdo
\t\tlet r0 @ abi.ret0
\t\tr0 = 7
\t\tret
\tend
end
''')
    write(pkg / 'src/entry.hydro', '''import "./sub/leaf.asm" as leaf
region text
\texport noinline function combined(): i64
\t\treturn leaf.seven() + 10
\tend
end
''')
    # Target-variant .asm modules (plat.asm + plat_abisysv_x64.asm + plat_abiaapcs64.asm)
    for fname, val in [('plat.asm', 1), ('plat_abisysv_x64.asm', 20), ('plat_abiaapcs64.asm', 25)]:
        write(app / fname, f'''// hydro: function tag(): i64
contract tag
\tinputs none
\toutputs abi.ret0
\tclobbers abi.ret0, flags
\tstack_net 0
end
region text
tag:
\tdo
\t\tlet r0 @ abi.ret0
\t\tr0 = {val}
\t\tret
\tend
end
''')
    write(app / 'main.asm', '''import "std/host_exe.asm" as host
import "pkgent" as pe
import "../pkg_ent/src/sub/leaf.asm" as leaf
import "plat.asm" as plat

region text
entry_main:
\tdo
\t\tlet sv0 @ abi.s0, r0 @ abi.ret0
\t\tframe save abi.lr, abi.s0, align 16
\t\t\tinvoke pe.combined
\t\t\tsv0 = r0
\t\t\tinvoke plat.tag
\t\t\tr0 += sv0
\t\tend
\t\tret
\tend
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=entry_main)
emit text
emit pe.text
emit leaf.text
emit plat.text
align host.PAGE_SIZE
text_end:
\temit host.footer
mem_end:
''')
    target = 'aapcs64' if platform.machine() == 'aarch64' else 'sysv_x64'
    expected_rc = 17 + (25 if target == 'aapcs64' else 20)
    exe = app / 'app_bin'
    run(SAPPHIRE, 'build', app / 'main.asm', '-t', target, '-o', exe, cwd=app)
    exe.chmod(0o755)
    assert subprocess.run([exe]).returncode == expected_rc
    # Also verify cross-ABI variant builds cleanly (distinct binary bytes from target variant).
    other = 'sysv_x64' if target == 'aapcs64' else 'aapcs64'
    exe_other = app / 'app_other'
    run(SAPPHIRE, 'build', app / 'main.asm', '-t', other, '-o', exe_other, cwd=app)
    assert exe_other.read_bytes() != exe.read_bytes()

    # Verify standalone hydro graph build also resolves package + relative .hydro + re-exports.
    hpkg = root / 'pkg_hydro'
    write(hpkg / 'sapphire.toml', '[package]\nhydro = "src/reexp.hydro"\n')
    write(hpkg / 'src/sub/hleaf.hydro', '''region text
\texport noinline function seven(): i64
\t\treturn 7
\tend
end
''')
    write(hpkg / 'src/reexp.hydro', '''export from "../../shared/util.hydro" { add_base }
export import "./sub/hleaf.hydro" as hsub
''')
    hroot_dir = root / 'happ'
    write(hroot_dir / 'sapphire.toml', '[packages]\npkgh = "../pkg_hydro"\n')
    hroot = hroot_dir / 'hroot.hydro'
    write(hroot, '''import "pkgh" as re
import "../pkg_ent/src/entry.hydro" as pe
region text
\texport function main(argc: u64, argv: **const u8, envp: **const u8): i64
\t\treturn pe.combined() + re.add_base(re.hsub.seven())
\tend
end
''')
    hout = root / 'hshared_out'
    hplan = hout / 'graph.json'
    hbin = hout / 'hroot_bin'
    run(HYDRO, 'build', hroot, '-t', target, '--out-dir', hout, '--plan', hplan, '-o', hbin, cwd=hroot_dir)
    assert subprocess.run([hbin]).returncode == 34

    # 2. Order-independent cycle detection (.hydro <-> .hydro in both directions)
    cyc = root / 'cycles'
    write(cyc / 'a.hydro', 'import "b.hydro" as b\nexport const x: u64 = 1\n')
    write(cyc / 'b.hydro', 'import "a.hydro" as a\nexport const y: u64 = 2\n')
    for start in (cyc / 'a.hydro', cyc / 'b.hydro'):
        err = run(HYDRO, 'compile', start, '--graph', '--out-dir', cyc / ('out_' + start.stem), success=False)
        assert 'cycl' in err.lower(), err

    # 3. Order-independent mixed .asm -> .hydro -> .asm cycle detection
    mcyc = root / 'mixed_cycles'
    write(mcyc / 'ok.asm', 'VAL = 1\n')
    write(mcyc / 'loop.hydro', '''import "loop_asm.asm" as la
region text
\texport function f(): i64
\t\treturn la.g()
\tend
end
''')
    write(mcyc / 'loop_asm.asm', '''// hydro: function g(): i64
import "loop.hydro" as lh
contract g
\tinputs none
\toutputs abi.ret0
\tclobbers abi.ret0, flags
\tstack_net 0
end
region text
g:
\tdo
\t\tframe save abi.lr, align 16
\t\t\tinvoke lh.f
\t\tend
\t\tret
\tend
end
''')
    write(mcyc / 'order1.asm', 'import "ok.asm" as ok\nimport "loop_asm.asm" as la\nnop\n')
    write(mcyc / 'order2.asm', 'import "loop.hydro" as lh\nimport "ok.asm" as ok\nnop\n')
    for entry in (mcyc / 'order1.asm', mcyc / 'order2.asm'):
        err = run(SAPPHIRE, 'build', entry, '-t', target, '-o', mcyc / (entry.stem + '.bin'),
                  cwd=mcyc, success=False)
        assert 'cycl' in err.lower(), (entry.name, err)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        check_default_cache(Path(directory))
        check_inputs(Path(directory))
        check_invalidation(Path(directory) / 'fanout')
        check_include_provenance(Path(directory) / 'includes')
        check_wide_exports(Path(directory))
        check_shadow_contract(Path(directory))
        check_output_paths(Path(directory))
        for abi in ('sysv_x64', 'aapcs64'):
            graph(Path(directory), abi)
        check_packages(Path(directory) / 'packages')
        check_shared_resolution(Path(directory) / 'shared_res')
