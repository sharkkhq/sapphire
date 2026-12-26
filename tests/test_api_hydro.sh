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
struct Point
	x: u64
end
export enum Mode: u8
	On
end
union Value
	point: Point
end
type Handle = distinct u64
const LIMIT: u64 = 9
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
shader compute shade, local=(1, 1, 1)
end
shader vertex transform
end
shader fragment color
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
    assert inspect(path, '--filter', 'compute').splitlines()[1:] == ['shader compute shade, local=(1, 1, 1) (:27)']
    assert not path.with_suffix('.asm').exists()

assembly = 'std/ds/writer.asm'
baseline = subprocess.check_output(['./bootstrap/sapphire', 'inspect', 'api', assembly, '--json'], text=True)
assert inspect(assembly, '--json') == baseline
assert any(i['kind'] == 'contract' and i['name'] == 'init' for i in items(assembly))
print('Hydro API inspection and assembly compatibility passed')
PY
