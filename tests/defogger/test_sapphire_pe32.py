"""Link one Sapphire function at two bases; check loader, decoder and xrefs together."""
from pathlib import Path
import json
import os
import shutil
import re
import subprocess as sp
import tempfile

root = Path(__file__).resolve().parents[2]
sapphire = os.environ.get('SAPPHIRE', root / 'sapphire')
defogger = os.environ.get('DEFOGGER', root / 'defogger')
if not shutil.which('lld-link') or not shutil.which('llvm-objdump'):
    if os.environ.get('CI_GROUP') == 'core':
        raise SystemExit('core CI requires lld-link and llvm-objdump')
    print('SKIP: PE32 linker and LLVM disassembly oracle unavailable')
    raise SystemExit(0)


def run(*args):
    return sp.check_output(args, text=True, timeout=15)

def query(command, dll, address, *args):
    return json.loads(run(defogger, command, dll, hex(address), *args))

source = '''export measure, function
region text, exec
measure:
	mov eax, [size_value]
	mov ecx, [size_value]
	fld dword [sample_value]
	fld dword [sample_value]
	fucompp
	fnstsw ax
	test al, al
	jne .done
	xor eax, eax
.done:
	ret
end
region data, alloc, write
size_value: dword 32
sample_value: dword 0x3f800000
end
'''

with tempfile.TemporaryDirectory() as d:
    tmp = Path(d)
    asm, obj, dll = (tmp / ('measure.' + ext) for ext in ['asm','obj','dll'])
    asm.write_text(source)
    run(sapphire,'build','-t','win32_x86','--emit','obj','--dllexport',asm,'-o',obj)
    for base in (0x400000,0x71000000):
        run('lld-link','/dll','/noentry','/machine:x86','/base:'+hex(base),'/out:'+str(dll),obj)
        dump = run('llvm-objdump','-d','--x86-asm-syntax=intel',dll)
        rows = re.findall(r'^\s*([a-f0-9]+):\s+((?:[a-f0-9]{2} )+)\s+(.+)$', dump, re.M)
        assert len(rows) == 10, dump
        starts = [int(row[0],16) for row in rows]
        lengths = [len(row[1].split()) for row in rows]
        assert starts[0] == base + 0x1000
        assert lengths == [5,6,6,6,2,2,2,2,2,1]
        insns = query('disas',dll, starts[0],'10')['instructions']
        assert [int(i['va'],16) for i in insns] == starts, insns
        assert [i['len'] for i in insns] == lengths, insns
        for i in range(4):
            addr = int(re.search(r'\[(0x[0-9a-f]+)\]', rows[i][2])[1],16)
            assert addr == base + 0x3000 + (4 if i>=2 else 0), rows[i]
            xrefs = query('xrefs',dll,addr)['xrefs']
            assert any(x['kind']=='data' and int(x['from'],16)==starts[i] and int(x['to'],16)==addr for x in xrefs), (xrefs,rows[i])
        assert int(insns[7]['target'],16) == starts[-1]
        blocks = query('cfg',dll, starts[0])['blocks']
        assert int(blocks[0]['end'],16) == starts[8], blocks[0]
        print(f'PASS: PE32 at {base:#x}: lengths, typed data references and branch boundaries match LLVM')
