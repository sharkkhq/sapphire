"""The resident workbench must describe the bytes it actually analyzed."""
import json
import os
from pathlib import Path
import subprocess as sp
import tempfile

exe = os.environ.get('DEFOGGER', Path(__file__).resolve().parents[2] / 'defogger')
org = '0x400000'


def context(path, arch, *args):
    return json.loads(sp.check_output([exe, 'context', path, org, '--org', org,
                                      '--arch', arch, '--expand', 'instructions', *args]))


with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / 'sample.bin'
    for code, status, start in [('ff', 'unsupported', org), ('1f2003d5ff', 'partial', '0x400004')]:
        path.write_bytes(bytes.fromhex(code))
        report = context(path, 'a64')
        assert report['status'] == status, report
        assert report['range']['bytes'] == len(path.read_bytes())
        assert report['unknown_regions']['items'][0]['at'] == start
        assert report['evidence'][-1]['bytes'] == [255]
        assert report['evidence'][-1]['width'] is None

    path.write_bytes(bytes.fromhex('48b801000000'))
    truncated = context(path, 'x64')
    assert truncated['status'] == 'unsupported' and truncated['constants']['count'] == 0
    path.write_bytes(bytes.fromhex('6a003d00000000c3'))
    zeros = context(path, 'i386')
    assert zeros['constants']['count'] == 2 and zeros['memory']['items'][0]['width'] == 4
    path.write_bytes(bytes.fromhex('b800000000' * 70 + 'c3'))
    initial = context(path, 'x64')
    assert initial['constants']['count'] == 70 and initial['constants']['items'][0]['value'] == '0x0'
    assert initial['boundary_evidence'][0]['source'] == 'inferred'
    assert initial['pagination']['next_cursor'] == 32
    assert context(path, 'x64', '--limit', '65')['pagination']['returned'] == 65
    with sp.Popen([exe, 'serve', '--mcp'], stdin=sp.PIPE, stdout=sp.PIPE, text=True) as server:
        def tool(name, **arguments):
            request = {'jsonrpc': '2.0', 'id': 1, 'method': 'tools/call',
                       'params': {'name': 'defogger_' + name, 'arguments': arguments}}
            print(json.dumps(request), file=server.stdin, flush=True)
            response = json.loads(server.stdout.readline())
            assert not response['result']['isError'], response
            return json.loads(response['result']['content'][0]['text'])

        image = tool('open', path=str(path), arch='x64', org=org)['image_id']
        args = dict(image_id=image, va=org, expand='instructions')
        assert tool('context', **args) == initial
        path.write_bytes(bytes.fromhex('b802000000c3'))
        assert tool('context', **args) == initial
        assert context(path, 'x64')['id'] != initial['id']
        path.write_bytes(b'')
        assert tool('context', **args, cursor=32)['evidence'][0]['va'] == '0x4000a0'
        events = [{'kind': 'insn', 'pc': pc, 'actor': 1} for pc in ['0x1', '0x400005', org]]
        tool('correlate', image_id=image, trace_text=''.join(json.dumps(e) + '\n' for e in events))
        observed = tool('context', **args)['observations']
        assert observed == [{'source': 'trace', 'first_event': 2, 'va': '0x400005', 'hits': 2}], observed
        server.stdin.close()
        assert server.wait(timeout=5) == 0
print('PASS: truncated tails, zero immediates, resident snapshot, paging, CLI/MCP parity and trace evidence')
