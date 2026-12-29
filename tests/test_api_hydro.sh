#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
python3 - "${SAPPHIRE:-$ROOT/sapphire}" <<'PY'
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def inspect(path, *options, short=False):
    verb = ['api'] if short else ['inspect', 'api']
    return subprocess.check_output([sys.argv[1], *verb, path, *options], text=True)


def items(path, *options):
    output = inspect(path, '--json', *options)
    assert output == inspect(path, '--json', *options, short=True)
    result = json.loads(output)
    assert result['file'] == str(path)
    return result['items']


for path, names in [
    ('std/ds/writer.hydro', ['Writer', 'init', 'put_byte', 'append', 'status']),
    ('std/alloc/arena_vm.hydro', ['ArenaVm', 'ArenaMark', 'init', 'alloc', 'restore', 'capacity']),
]:
    text = inspect(path)
    source = Path(path).read_text().splitlines()
    found = {item['name']: item for item in items(path)}
    assert 'assert' not in found and '_align_up' not in found
    for name in names:
        item = found[name]
        assert name in text and name in source[item['line'] - 1]
        if item['kind'] == 'function':
            assert item['hydro'].startswith(source[item['line'] - 1].strip())
    if 'Writer' in found:
        assert 'output: *u8' in found['Writer']['fields']
        assert found['put_byte']['stack_max'] == '0'
        assert 'stack_max 0 spills 0 calls none' in found['put_byte']['hydro']

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'standalone.hydro'
    source = r'''// export function commented()
export struct Point
	x: u64
end
export enum Mode: u8
	On
end
export union Value
	point: Point
end
export type Handle = distinct u64
export const LIMIT: u64 = 9
export const LABEL = "a\"b//c" // trailing comment
region text
	function hidden()
		if true then return end
	end
	export function scale(
		value: u64
	): u64 // signature
		if true then
			const LOCAL: u64 = 4
		end
		return value
	end
end
export shader compute shade, local=(1, 1, 1)
end
export shader vertex transform
end
export shader fragment color
end
const PRIVATE = 1
struct Hidden
	value: u64
end
type Internal = u64
enum Secret: u8
	Off
end
union Storage
	value: u64
end
shader vertex private_vertex
end'''
    path.write_bytes(source.replace('\n', '\r\n').encode())
    expected = [
        ('struct', 'Point', 2), ('enum', 'Mode', 5), ('union', 'Value', 8),
        ('type', 'Handle', 11), ('const', 'LIMIT', 12), ('const', 'LABEL', 13),
        ('function', 'scale', 18), ('shader', 'shade', 27),
        ('shader', 'transform', 29), ('shader', 'color', 31),
    ]
    text = inspect(path)
    records = items(path)
    assert [(i['kind'], i['name'], i['line']) for i in records] == expected, records
    for kind, name, line in expected:
        assert name in text and kind in text
    assert records[5]['hydro'] == r'export const LABEL = "a\"b//c"'
    assert records[6]['hydro'].splitlines() == ['export function scale(', '\t\tvalue: u64', '\t): u64']
    assert items(path, '--filter', 'ScAlE') == [records[6]]
    assert items(path, '--filter', 'distinct') == [records[3]]
    assert items(path, '--filter', 'missing') == []
    assert inspect(path, '--filter', 'compute').splitlines()[1:] == ['export shader compute shade, local=(1, 1, 1) (:27)']
    assert not path.with_suffix('.asm').exists()

    def serve(*requests, options=()):
        data = ''.join(json.dumps(dict(jsonrpc='2.0', id=i, method=method, params=params)) + '\n'
                       for i, (method, params) in enumerate(requests, 1))
        output = subprocess.check_output([sys.argv[1], 'serve', *options], input=data, text=True)
        return [json.loads(line)['result'] for line in output.splitlines()]

    projection = dict(file=str(path), symbol='scale')
    original = path.read_bytes()
    outline, opened, applied = serve(
        ('api.outline', dict(file=str(path))), ('project.open', projection),
        ('project.apply', dict(**projection, body='nop', write=True)))
    assert outline['items'] == records
    assert opened['hydro'] == records[6]['hydro']
    assert not applied['ok'] and 'Hydro' in applied['error'] and path.read_bytes() == original

    for source in ['', '// export function commented()\n']:
        path.write_text(source)
        assert items(path) == []

    path.write_text('export function broken(\n\ta: u64\n')
    assert inspect(path).splitlines()[1:] == ['function broken (:1)']

    # Export markers make premature body exits visible even with private items filtered.
    path.write_text('''export function fields()
	local value = s.end
	export const INNER_FIELD = 1
end
export function cleanup()
	defer do
		release()
	end
	export const INNER_DEFER = 2
	defer release()
end
export const AFTER = 3
''')
    assert [i['name'] for i in items(path)] == ['fields', 'cleanup', 'AFTER']

    wrapped = path.with_suffix('.asm')
    wrapped.write_text('''// hydro: function wrapped()
if_arch x86
elseif_arch aarch64
else
end
if_abi sysv_x64
elseif_abi aapcs64
contract wrapped
end
end
''')
    assert items(wrapped)[0]['hydro'] == 'function wrapped()'

main = next(i for i in items('tests/hydro/fixtures/e2e_suite.hydro') if i['name'] == 'hydro_main')
assert main['kind'] == 'function' and main['hydro'] == 'export "c" function hydro_main(): u64'

setup = {i['name']: i for i in items('std/bifrost/ergo_setup.hydro')}
for name in ['RendererSetup.open', 'RendererSetup.close']:
    assert setup[name]['kind'] == 'function' and setup[name]['hydro'].startswith(f'export function {name}(')
assert setup['RendererSetup']['kind'] == 'struct'
assert {'DEVICE', 'DEPTH', 'SWAPCHAIN', 'READY'}.isdisjoint(setup)

slab = Path('std/alloc/slab.asm')
signatures = [line.lstrip().removeprefix('// hydro: ') for line in slab.read_text().splitlines() if line.lstrip().startswith('// hydro: ')]
assert len(signatures) == 13
assert [(i['name'], i['hydro']) for i in items(slab) if i.get('hydro')] == [
    (sig.split('(')[0].split()[1], sig) for sig in signatures]

assembly = 'std/ds/bytebuf.asm'
baseline = json.loads(subprocess.check_output(['./bootstrap/sapphire', 'inspect', 'api', assembly, '--json']))
# Stage 0 omits annotations separated from a contract by if_arch.
source = Path(assembly).read_bytes()
lines = source.splitlines()
for item in baseline['items']:
    if item['kind'] != 'contract' or not lines[item['line'] - 2].startswith(b'if_arch '):
        continue
    annotation = lines[item['line'] - 3]
    assert annotation.startswith(b'// hydro: ')
    item['hydro'] = annotation.removeprefix(b'// hydro: ').decode()
    item['start_off'] = source.index(annotation)
assert json.loads(inspect(assembly, '--json')) == baseline
assert any(i['kind'] == 'contract' and i['name'] == 'init' for i in items(assembly))
print('Hydro API inspection and assembly compatibility passed')
PY
