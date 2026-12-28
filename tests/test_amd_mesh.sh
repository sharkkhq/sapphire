#!/usr/bin/env bash
# Offline packet/ISA oracle by default. --run [--all-gpus] submits raw GFX10.3 IBs.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/probe.asm" "$tmp/probe.bin"; rmdir "$tmp"' EXIT
sap=${SAPPHIRE:-./sapphire}
abis=sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64
"$sap" check --contracts --target "$abis" --check-unemitted --std-pin --pin-safe std/gpu/amd/mesh.hydro 2>&1 | sed '/^\[PROVEN  \]/d'
cat > "$tmp/probe.asm" <<'ASM'
import "std/gpu/amd/mesh.hydro" as mesh
assert $ == 0
import "std/gpu/amd/pm4.hydro" as pm4
import "std/gpu/amd/gfx.hydro" as gfx
import "std/gpu/drm/amdgpu_rt.asm" as drm
import "std/gpu/types.asm" as gt
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/bifrost/shaders.hydro" as sh

qword mesh.emit_mesh_pipeline, mesh.emit_mesh_dispatch, mesh.enc_gs_alloc_req
qword mesh.enc_exp_prim, mesh.enc_exp_pos0, mesh.enc_exp_param0
qword gfx.emit_draw, pm4.emit_draw_index2_only, gfx.emit_end_pass, pm4.emit_pad_align
qword drm.open_path, drm.bo_alloc, drm.submit_ib, drm.wait_cs, drm.bo_free, drm.close
qword drm.AmdgpuDevice.SIZE, gt.GpuSlab.SIZE, gfx.AmdGfxDrawDesc.SIZE
qword vs_code, fs_code, shader_end, vs_code.FULLREGS, vs_code.CONSTVEC4S, fs_code.FULLREGS
emit mesh.text
emit pm4.text
emit gfx.text
emit mem.text
emit linux.text
emit drm.text
shader vertex position
	v4 = in_pos.x
	v5 = in_pos.y
	v6 = in_pos.z
	v7 = in_pos.w
	v8 = in_col.x
	v9 = in_col.y
	v10 = in_col.z
	v11 = in_col.w
	end_shader
end
align 256
vs_code: emit position as amd_rdna2
align 256
fs_code: emit sh.basic_fs as amd_rdna2
shader_end:
ASM
"$sap" build -t sysv_x64 "$tmp/probe.asm" -o "$tmp/probe.bin"
python3 -I - "$tmp/probe.bin" "$@" <<'PY'
import argparse
import ctypes as c
import mmap
import os
from pathlib import Path
import platform
import re
import statistics
import struct
import subprocess
import sys
import time

parser = argparse.ArgumentParser(prog='tests/test_amd_mesh.sh', allow_abbrev=False)
parser.add_argument('image', type=Path)
parser.add_argument('--run', action='store_true')
parser.add_argument('--all-gpus', action='store_true')
args = parser.parse_args()
if args.all_gpus and not args.run:
    parser.error('--all-gpus requires --run')
if (sys.platform, platform.machine()) != ('linux', 'x86_64'):
    parser.error('native PM4 probe requires Linux x86_64')

image = args.image.read_bytes()
code = mmap.mmap(-1, len(image), flags=mmap.MAP_PRIVATE)
code.write(image)
base = c.addressof(c.c_char.from_buffer(code))
if c.CDLL(None).mprotect(c.c_void_p(base), c.c_size_t(len(image)), mmap.PROT_READ | mmap.PROT_EXEC):
    raise RuntimeError('mprotect RX failed')
U = c.c_uint64
entries = struct.unpack_from('<25Q', image)
(pipeline, dispatch, alloc_req, prim, pos, param, state, indexed, finish, pad,
 open_path, allocate, submit, wait, free, close) = (
    c.CFUNCTYPE(U, *([U]*arity))(base+offset)
    for offset, arity in zip(entries, [2,3,3,1,1,1,2,3,2,2,2,4,6,5,2,1]))
device_size, slab_size, draw_size, vs, fs, end, vs_regs, params, fs_regs = entries[16:]
for fn, name in zip((open_path, allocate, submit, wait, free, close),
                    ('open_path', 'bo_alloc', 'submit_ib', 'wait_cs', 'bo_free', 'close')):
    fn.__name__ = name


def packets(words):
    i = 0
    while i < len(words):
        header = words[i]
        stop = i + 2 + ((header >> 16) & 0x3fff)
        assert header >> 30 == 3 and stop <= len(words), (i, hex(header))
        yield (header >> 8) & 255, words[i:stop]
        i = stop


def mesh_desc(address):
    return (U*3)(address, 12 | (4 << 32), 2)


def offline():
    words = (c.c_uint32*64)()
    stream = (U*3)(c.addressof(words), 1, 63)
    st = c.addressof(stream)
    desc = mesh_desc(0x123456780000)
    def reject(fn, *values):
        before = bytes(words), bytes(stream)
        assert fn(st, *values) == 0 and before == (bytes(words), bytes(stream))
    for address in (0, 257, 1 << 48):
        bad = mesh_desc(address)
        reject(pipeline, c.addressof(bad))
    for field in (2, 3, 4):
        for value in (0, 257):
            bad = mesh_desc(desc[0])
            struct.pack_into('<I', bad, 4*field, value)
            reject(pipeline, c.addressof(bad))
    for n, lanes in ((0,32), (1 << 32,32), (1,0), (1,257)):
        reject(dispatch, n, lanes)
    stream[2] = 54
    reject(pipeline, c.addressof(desc))
    stream[2] = 62
    assert pipeline(st, c.addressof(desc)) == 1
    reject(dispatch, 64, 32)
    stream[2] = 63
    assert dispatch(st, 64, 32) == 1 and stream[1] == 63
    regs = {}
    commands = list(packets(words[1:63]))
    for op, packet in commands[:-2]:
        address = {0x69:0x28000, 0x76:0xb000, 0x79:0x30000, 0x7a:0x30000}[op]
        assert packet[1] >> 16 == (0x1000 if op == 0x7a else 0)
        for i, value in enumerate(packet[2:]):
            reg = address + 4*((packet[1] & 0xffff)+i)
            assert reg not in regs
            regs[reg] = value
    expected = {0xb320:0x34567800, 0xb324:0x12, 0xb228:0x2e0c0001, 0xb22c:0,
                0xb21c:0x3fffff, 0xb204:0xffff, 0x28b54:0x492020, 0x28a44:0x400801,
                0x28b90:4, 0x28aac:1, 0x28a6c:2, 0x2881c:0, 0x286c4:0, 0x30980:0,
                0x28708:1, 0x2870c:4, 0x287fc:4, 0x28b4c:2, 0x3096c:513, 0x30908:1, 0x28b38:32}
    assert regs == expected, regs.items() ^ expected.items()
    assert commands[-2:] == [(0x2f,[0xc0002f00,1]), (0x2d,[0xc0012d00,64,2])]
    assert prim(256) == pos(253) == param(253) == 0
    assert alloc_req(c.addressof(words), 257, 2) == 0
    print('PASS: zero-byte import, PM4 register shadow, exact capacity and atomic rejection')


mc = ['llvm-mc', '-triple=amdgcn', '-mcpu=gfx1031']

def assemble(source):
    output = subprocess.check_output(mc+['--show-encoding'], input=source, text=True)
    return bytes(int(x, 16) for group in re.findall(r'encoding: \[([^\]]+)\]', output)
                 for x in group.split(','))


def shader(grid):
    # TL red, TR and BL green, BR blue. The shared diagonal must be green.
    step = 2/grid
    origin = 1 - step/4
    request = c.create_string_buffer(12)
    assert alloc_req(c.addressof(request), 4, 2) == 12
    setup = '''
        s_mov_b32 exec_lo, 3
        v_readfirstlane_b32 s8, v5
        v_mov_b32 v0, 0x200400
        v_mov_b32 v3, 0x100803
        s_mov_b32 vcc_lo, 2
        v_cndmask_b32 v0, v0, v3, vcc_lo
    '''
    # Drain the primitive export before changing EXEC for vertex lanes.
    vertices = f'''
        s_waitcnt expcnt(0)
        s_mov_b32 exec_lo, 15
        v_mov_b32 v5, s8
        v_and_b32 v1, 7, v5
        v_lshrrev_b32 v2, 3, v5
        v_cvt_f32_u32 v1, v1
        v_cvt_f32_u32 v2, v2
        v_mul_f32 v1, {step}, v1
        v_mul_f32 v2, {-step}, v2
        v_add_f32 v4, {-origin}, v1
        v_add_f32 v5, {origin}, v2
        v_mov_b32 v6, 0.5
        v_mov_b32 v7, 1.0
        v_mov_b32 v8, 0
        v_mov_b32 v9, 1.0
        v_mov_b32 v10, 0
        v_mov_b32 v11, 1.0
        s_mov_b32 exec_lo, 10
        v_add_f32 v4, {step/2}, v4
        s_mov_b32 exec_lo, 12
        v_add_f32 v5, {-step/2}, v5
        s_mov_b32 exec_lo, 9
        v_mov_b32 v9, 0
        s_mov_b32 exec_lo, 1
        v_mov_b32 v8, 1.0
        s_mov_b32 exec_lo, 8
        v_mov_b32 v10, 1.0
        s_mov_b32 exec_lo, 15
    '''
    binary = (request.raw + assemble(setup) + struct.pack('<Q', prim(0)) + assemble(vertices)
              + struct.pack('<QQ', pos(4), param(8)) + assemble('s_endpgm\n'))
    reference = f'''s_mov_b32 m0, 0x2004
        s_sendmsg sendmsg(MSG_GS_ALLOC_REQ)
        {setup}
        exp prim v0, off, off, off done
        {vertices}
        exp pos0 v4, v5, v6, v7 done
        exp param0 v8, v9, v10, v11
        s_endpgm
    '''
    assert binary == assemble(reference)
    dis = subprocess.check_output(mc+['--disassemble'], text=True,
                                  input=' '.join(f'0x{x:02x}' for x in binary)+'\n')
    # Encoding equality alone cannot catch an unsafe export/mask transition.
    assert re.search(r'exp prim[^\n]*done\s+s_waitcnt expcnt\(0\)\s+s_mov_b32 exec_lo, 15', dis), dis
    for instruction in ('s_sendmsg sendmsg(MSG_GS_ALLOC_REQ)', 'exp pos0', 'exp param0', 's_endpgm'):
        assert instruction in dis, dis
    if grid == 1:
        print(dis)
    return binary


def checked(fn, *values):
    rc = c.c_int64(fn(*values)).value
    if rc:
        raise RuntimeError(f'AMDGPU {fn.__name__}: {rc}')


def verify(cpu, width, grid):
    pixels = (c.c_uint32*(width*width)).from_address(cpu)
    tile = width//grid
    counts = [0, 0, 0]
    for y in range(width):
        for x in range(width):
            a, b = x%tile-tile//4, y%tile-tile//4
            index = 0
            if 0 <= a < tile//2 and 0 <= b < tile//2:
                index = 1 if a+b+1 < tile//2 else 2
            expected = 0xa5a5a5a5
            if index:
                distance = abs((a+b+1)/(tile//2) - 1)
                green = round(255*(1-distance))
                corner = round(255*distance)
                expected = 0xff000000 | green << 8 | corner << (0 if index == 1 else 16)
            actual = pixels[y*width+x]
            if actual != expected:
                from collections import Counter
                colors = Counter(map(hex, pixels)).most_common(5)
                raise ValueError(f'{width}x{width} ({x},{y}) expected {expected:#010x}, got {actual:#010x}; colors {colors}')
            counts[index] += 1
    return counts


def exercise(dev, slab, node):
    gpu, cpu, length = slab[:3]
    assert cpu and length >= 0x60000 and end-vs <= 0x4000
    c.memmove(cpu+0x10000, image[vs:end], end-vs)
    for offset, program in zip((0x14000,0x15000), programs):
        assert len(program) <= 4096
        c.memmove(cpu+offset, program, len(program))
    target = 0x20000
    seq = U()

    def record(grid, mesh, offset):
        width = 64 if grid == 1 else 256
        stream = (U*3)(cpu+offset, 0, 4096)
        st = c.addressof(stream)
        desc = c.create_string_buffer(draw_size)
        struct.pack_into('<QII', desc, 0, gpu+target, width, width)
        struct.pack_into('<QII', desc, 24, gpu+0x10000, vs_regs, params)
        struct.pack_into('<QI', desc, 48, gpu+0x10000+fs-vs, fs_regs)
        # gfx requires a nonzero VS descriptor even in state-only mode.
        # Strip its VS user data before submission; no VB is bound for NGG.
        struct.pack_into('<QII', desc, 72, gpu if mesh else gpu+0x18000, 32, 0)
        struct.pack_into('<II', desc, 112, 0 if mesh else 1, 16)
        assert state(st, c.addressof(desc)) == 1
        if mesh:
            words = (c.c_uint32*stream[1]).from_address(stream[0])
            keep = [v for op, packet in packets(words) if not (op == 0x76 and packet[1] == 0x4c)
                    for v in packet]
            assert len(keep) == len(words)-18
            words[:len(keep)] = keep
            stream[1] = len(keep)
            program = mesh_desc(gpu+(0x14000 if grid == 1 else 0x15000))
            assert pipeline(st, c.addressof(program)) == 1
            assert dispatch(st, grid*grid, 32) == 1
        else:
            assert indexed(st, gpu+0x1c000, grid*grid*6) == 1
        assert finish(st, 0) == 1 and pad(st, 8) == 1
        return gpu+offset, stream[1]*4

    def execute(ib):
        start = time.monotonic_ns()
        checked(submit, dev, 0, 0, *ib, c.addressof(seq))
        checked(wait, dev, 0, 0, seq.value, start+5_000_000_000)
        return time.monotonic_ns()-start

    c.memset(cpu+target, 0xa5, 64*64*4)
    execute(record(1, True, 0))
    counts = verify(cpu+target, 64, 1)
    print(f'{node} 64x64 NGG PASS background/triangle0/triangle1={counts}', flush=True)
    vertices, indices = bytearray(), bytearray()
    for i in range(64):
        for corner in range(4):
            x = (i%8)*32 + 8 + 16*(corner%2)
            y = (i//8)*32 + 8 + 16*(corner//2)
            vertices += struct.pack('<8f', x/128-1, 1-y/128, 0.5, 1, corner == 0, corner in (1,2), corner == 3, 1)
        indices += struct.pack('<6H', *(4*i+j for j in (0,1,2,3,2,1)))
    c.memmove(cpu+0x18000, bytes(vertices), len(vertices))
    c.memmove(cpu+0x1c000, bytes(indices), len(indices))
    ibs = [record(8, True, 0), record(8, False, 0x4000)]
    for ib in ibs:
        c.memset(cpu+target, 0xa5, 256*256*4)
        execute(ib)
        verify(cpu+target, 256, 8)
    times = [[], []]
    for r in range(-4, 21):
        for i in (r%2, 1-r%2):
            elapsed = execute(ibs[i])
            if r >= 0:
                times[i].append(elapsed)
    print(f'{node} 256x256 128 triangles PASS, 21 paired rounds median submit-to-fence us: ' +
          ', '.join(f'{label}={statistics.median(t)/1000:.3f}' for label,t in zip(('NGG','VS+IB'),times)))


def live(node, expected):
    device, slab = c.create_string_buffer(device_size), (U*(slab_size//8))()
    dev = c.addressof(device)
    path = c.create_string_buffer(os.fsencode(node))
    checked(open_path, dev, c.addressof(path))
    try:
        pci, = struct.unpack_from('<I', device, 12)
        ip = struct.unpack_from('<II', device, 84)
        if ip != (10,3) or pci not in (0x73df, 0x164e) or (expected and pci != expected):
            raise RuntimeError(f'{node}: unexpected PCI {pci:#x}, GFX {ip}')
        print(f'{node} PCI {pci:#x} GFX10.3', flush=True)
        checked(allocate, dev, 0x60000, 1|2|8|16, c.addressof(slab))
        try:
            exercise(dev, slab, node)
        finally:
            checked(free, dev, c.addressof(slab))
    finally:
        checked(close, dev)


offline()
programs = [shader(grid) for grid in (1,8)]
if args.run:
    nodes = {'/dev/dri/renderD128':0x73df, '/dev/dri/renderD129':0x164e} if args.all_gpus else {
        os.getenv('AMDGPU_RENDER_NODE','/dev/dri/renderD128'):None}
    journal = ['journalctl','-k','--no-pager','--show-cursor']
    cursor = subprocess.check_output(journal+['-n','1'], text=True).split('-- cursor: ')[1].strip()
    try:
        for node, pci in nodes.items():
            live(node, pci)
    finally:
        log = subprocess.check_output(journal+['--after-cursor',cursor], text=True)
        faults = [line for line in log.splitlines() if re.search(r'amdgpu.*(fault|timeout|reset|hang|error)|GPU fault|ring .*timeout',line,re.I)]
        if faults:
            raise RuntimeError('\n'.join(faults))
        print('Kernel journal: zero GPU faults')
PY
