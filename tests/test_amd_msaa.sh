#!/usr/bin/env bash
# Offline by default. --run [--all-gpus] also exercises the raw GFX10.3 queue.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/probe.asm" "$tmp/probe.bin"; rmdir "$tmp"' EXIT
sap=${SAPPHIRE:-./sapphire}
abis=sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64
"$sap" check --target "$abis" --check-unemitted --std-pin --pin-safe std/gpu/amd/msaa.hydro
cat > "$tmp/probe.asm" <<'ASM'
import "std/gpu/amd/msaa.hydro" as aa
assert $ == 0
import "std/gpu/amd/pm4.hydro" as pm4
import "std/gpu/amd/gfx.hydro" as gfx
import "std/gpu/drm/amdgpu_rt.asm" as drm
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/bifrost/shaders.hydro" as sh

// Position-independent entry table for the host-side packet and pixel oracle.
qword aa.msaa_surface_bytes, aa.emit_msaa_state, aa.emit_msaa_color0, aa.emit_msaa_resolve
qword gfx.emit_draw, gfx.emit_bind_vs_vb, pm4.emit_draw_auto, gfx.emit_end_pass, pm4.emit_pad_align
qword drm.open_path, drm.bo_alloc, drm.submit_ib, drm.wait_cs, drm.bo_free, drm.close
qword vs_code, fs_code, shader_end, vs_code.FULLREGS, vs_code.CONSTVEC4S, fs_code.FULLREGS
qword copy_code, copy_code.FULLREGS, gfx.write_tex_desc
emit aa.text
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
align 256
copy_code: emit aa.detile as amd_rdna2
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

parser = argparse.ArgumentParser(prog='tests/test_amd_msaa.sh', allow_abbrev=False)
parser.add_argument('image', type=Path)
parser.add_argument('--run', action='store_true')
parser.add_argument('--all-gpus', action='store_true')
args = parser.parse_args()
if args.all_gpus and not args.run:
    parser.error('--all-gpus requires --run')
if (sys.platform, platform.machine()) != ('linux', 'x86_64'):
    parser.error('the native packet probe requires Linux x86_64')

# Load only the freshly assembled, relocation-free Sapphire routines, never RWX.
image = args.image.read_bytes()
code = mmap.mmap(-1, len(image), flags=mmap.MAP_PRIVATE)
code.write(image)
base = c.addressof(c.c_char.from_buffer(code))
if c.CDLL(None).mprotect(c.c_void_p(base), c.c_size_t(len(image)), mmap.PROT_READ | mmap.PROT_EXEC):
    raise RuntimeError('mprotect RX failed')
U = c.c_uint64
entries = struct.unpack_from('<21Q', image)
(size, state, color, resolve, pipeline, bind, draw, finish, pad,
 open_path, allocate, submit, wait, free, close) = (
    c.CFUNCTYPE(U, *([U] * arity))(base + offset)
    for offset, arity in zip(entries, [4,2,5,7,2,3,3,2,2,2,4,6,5,2,1]))
vs, fs, end, vs_regs, params, fs_regs = entries[15:]
copy, copy_regs, tex_fn = struct.unpack_from('<3Q', image, 21*8)
texture = c.CFUNCTYPE(U, *([U]*6))(base+tex_fn)
for fn, name in zip((open_path, allocate, submit, wait, free, close),
                    ('open_path', 'bo_alloc', 'submit_ib', 'wait_cs', 'bo_free', 'close')):
    fn.__name__ = name

# Standard sample coordinates measured from the top left in sixteenths.
positions = {1: [(8,8)], 2: [(12,12),(4,4)], 4: [(6,2),(14,6),(2,10),(10,14)],
             8: [(9,5),(7,11),(13,9),(5,3),(3,13),(1,7),(11,15),(15,1)]}

def packets(words):
    i = 0
    while i < len(words):
        header = words[i]
        stop = i + 2 + ((header >> 16) & 0x3fff)
        assert header >> 30 == 3 and stop <= len(words) and not header & 255, (i, hex(header), len(words))
        yield (header >> 8) & 255, words[i+1:stop]
        i = stop

def offline():
    words = (c.c_uint32 * 256)()
    scratch = 0x567800000000
    stream = (U * 6)(c.addressof(words), 0, len(words), scratch, 0x400000, 0x500000)
    st = c.addressof(stream)
    src, dst = 0x123456780000, 0xabcdef000000
    def reject(fn, *values):
        before = bytes(words), bytes(stream)
        assert fn(st, *values) == 0 and before == (bytes(words), bytes(stream))
    for n in (0, 3, 5, 7, 9, 16, 2**32+1):
        assert size(1, 1, 4, n) == 0
        reject(state, n)
        reject(color, src, 64, 64, n)
        reject(resolve, src, dst, 64, 64, 64, n)
    reject(resolve, src, dst, 65, 64, 64, 2)
    reject(resolve, src, dst+1, 64, 64, 64, 4)
    reject(color, src+256, 64, 64, 4)
    reject(color, src, 0, 64, 4)
    assert size(1,1,1,1) == 65536 and size(129,257,4,8) == 6*65536*8
    for log, (n, points) in enumerate(positions.items()):
        locs = bytes((((y-8)&15)<<4) | ((x-8)&15) for x,y in points).ljust(16, b'\0')
        distance = max(abs(a-8) for xy in points for a in xy)
        raster = {0x28be0: 16 | log | distance<<13 | log<<20, 0x28804: 0x170000 | log,
                  0x28a48: 2 | (n>1), 0x28c38: 0xffffffff, 0x28c3c: 0xffffffff}
        raster.update({0x28bf8+4*i: v for i,v in enumerate(struct.unpack('<16I', locs*4))})
        source = {0x28c60: (src>>8)&0xffffffff, 0x28e40: src>>40, 0x28c6c: 0,
                  0x28c70: 0x28028, 0x28c74: 22 | log<<12 | log<<15, 0x28c78: 0,
                  0x28ec0: 64<<14 | 62, 0x28ee0: 0x09000001 | 27<<14}
        target = {0x28c9c: (scratch>>8)&0xffffffff, 0x28e44: scratch>>40, 0x28ca8: 0,
                  0x28cac: 0x28028, 0x28cb0: 0, 0x28cb4: 0, 0x28ec4: 64<<14 | 62,
                  0x28ee4: 0x09000001 | 27<<14, 0x28808: 0xcc0031, 0x28238: 255, 0x2823c: 15}
        cases = [(state, (n,), raster), (color, (src,65,63,n), source)]
        if n > 1:
            cases.append((resolve, (src,dst,65,63,128,n), raster | source | target))
        for fn, values, expected in cases:
            stream[1], stream[2] = 1, len(words)
            assert fn(st, *values) == 1
            regs, ops, draws = {}, [], []
            for op, payload in packets(words[1:stream[1]]):
                if op == 0x69:
                    for i, value in enumerate(payload[1:]):
                        offset = 0x28000 + (payload[0]+i)*4
                        assert offset not in regs
                        regs[offset] = value
                else:
                    if op == 0x2d:
                        draws.append(regs)
                        regs = {}
                    ops.append((op, payload))
            flush = [(0x46,[0x410]), (0x46,[0x31])]
            if fn == resolve:
                triangle = [(0x2f,[1]), (0x2d,[3,2])] + flush
                barrier = [(0x37,[0x100500,0x400030,0,0]),
                           (0x49,[0x300514,1<<29,0x400030,0,1,0,0]),
                           (0x3c,[0x13,0x400030,0,1,0xffffffff,10]),
                           (0x58,[0,0xffffffff,255,0,0,10,0xc300])]
                shaders = [(0x76,[8,0x5000,0]), (0x76,[12,0x400000,0])]
                assert ops == flush + triangle + barrier + shaders + triangle, ops
                assert len(draws) == 2 and not regs
                assert draws[0] == expected, draws[0].items() ^ expected.items()
                linear = source | {0x28c60:(dst>>8)&0xffffffff, 0x28e40:dst>>40,
                                   0x28c74:0, 0x28ec0:127<<14 | 62, 0x28ee0:0x09000001,
                                   0x28cac:0, 0x28808:0xcc0011, 0x28238:15, 0x2823c:15}
                assert draws[1] == single | linear
            else:
                assert not ops and regs == expected, regs.items() ^ expected.items()
                if n == 1 and fn == state:
                    single = regs
            stream[2], stream[1] = stream[1]-1, 1
            reject(fn, *values)
    print('PASS: zero-byte import, six ABIs, sizing, PM4 state/color/resolve and atomic rejection')

def checked(fn, *values):
    rc = c.c_int64(fn(*values)).value
    if rc:
        raise RuntimeError(f'AMDGPU {fn.__name__} returned {rc}')

def verify(cpu, width, n):
    # y = (width - x) * 851/1024 avoids ties and hits every coverage count.
    pixels = c.string_at(cpu, width*width*4)
    levels = set()
    for y in range(width):
        for x in range(width):
            hits = sum((16*(width-x)-a)*851 > (16*y+b)*1024 for a,b in positions[n])
            expected = (255*hits + n//2)//n
            i = (y*width+x)*4
            actual = pixels[i:i+4]
            if actual != bytes([expected]*3+[255]):
                raise ValueError(f'{width} {n}x ({x},{y}) {hits}/{n}: expected {expected}, got {tuple(actual)}; red levels {sorted(set(pixels[::4]))}')
            levels.add(expected)
    assert len(levels) == n+1
    return sorted(levels)

def exercise(dev, slab, node):
    gpu, cpu, length = slab[:3]
    assert not gpu & 65535 and cpu and length >= 0x60000 + size(256,256,4,8)
    assert end-vs <= 0x8000
    c.memmove(cpu+0x10000, image[vs:end], end-vs)
    vertices = b''
    for white, points in [(0, [(-1,1),(3,1),(-1,-3)]),
                          (1, [(-1,1),(1,1),(-1,1-2*851/1024)])]:
        for x,y in points:
            vertices += struct.pack('<8f', x,y,0.5,1,white,white,white,1)
    for x,y in [(-1,1),(3,1),(-1,-3)]:
        vertices += struct.pack('<8f',x,y,0.5,1,(x+1)/2,(1-y)/2,0,1)
    c.memmove(cpu+0x18000, vertices, len(vertices))
    vb, dst, src = gpu+0x18000, gpu+0x20000, gpu+0x60000
    scratch = gpu+0x260000
    seq = U()
    def record(width, n, offset):
        stream = (U*6)(cpu+offset, 0, 4096, scratch, gpu+0x19000, gpu+0x10000+copy-vs)
        st = c.addressof(stream)
        desc = c.create_string_buffer(128)
        struct.pack_into('<QII', desc, 0, dst, width, width)
        struct.pack_into('<QII', desc, 24, gpu+0x10000, vs_regs, params)
        struct.pack_into('<QI', desc, 48, gpu+0x10000+fs-vs, max(fs_regs,copy_regs))
        struct.pack_into('<QII', desc, 72, vb, 32, 3)
        struct.pack_into('<I', desc, 116, 16)  # AMD_GFX_DRAW_STATE_ONLY
        assert pipeline(st, c.addressof(desc)) == 1
        assert state(st, n) == 1
        if n > 1:
            assert color(st, src, width, width, n) == 1
        assert draw(st, 3, 1) == 1  # opaque black, including every sample
        assert bind(st, vb+96, 32) == 1
        assert draw(st, 3, 1) == 1
        if n > 1:
            assert bind(st, vb+192, 32) == 1
            assert texture(cpu+0x19000, scratch, width, width, 0, 1)
            tex = (c.c_uint32*12).from_address(cpu+0x19000)
            tex[3] |= 27<<20
            tex[4] = 0
            assert resolve(st, src, dst, width, width, width, n) == 1
        assert finish(st, 0) == 1 and pad(st, 8) == 1
        return gpu+offset, stream[1]*4
    def execute(ib):
        start = time.monotonic_ns()
        checked(submit, dev, 0, 0, *ib, c.addressof(seq))
        checked(wait, dev, 0, 0, seq.value, start+5_000_000_000)
        return time.monotonic_ns()-start
    for n in positions:
        c.memset(cpu+0x20000, 0xa5, 64*64*4)
        c.memset(cpu+0x60000, 0xda, size(64,64,4,n))
        execute(record(64, n, 0))
        if n > 1:
            raw = (c.c_uint32 * (size(64,64,4,n)//4)).from_address(cpu+0x60000)
            assert sum(v in (0xff000000,0xffffffff) for v in raw) == 64*64*n
        print(f'{node} 64x64 {n}x PASS: {verify(cpu+0x20000, 64, n)}', flush=True)
    ibs = [record(256, 1<<i, i*16384) for i in range(4)]
    times = [[] for _ in ibs]
    for r in range(-4,21):
        for slot in range(4):
            i = (slot+r)%4
            elapsed = execute(ibs[i])
            if r >= 0:
                times[i].append(elapsed)
            if r == 20:
                verify(cpu+0x20000, 256, 1<<i)
    print(f'{node} 256x256 21 paired rounds, median submit-to-fence us: ' +
          ', '.join(f'{1<<i}x {statistics.median(t)/1000:.3f}' for i,t in enumerate(times)))

def live(node):
    device, slab = c.create_string_buffer(160), (U*6)()
    dev = c.addressof(device)
    path = c.create_string_buffer(os.fsencode(node))
    checked(open_path, dev, c.addressof(path))
    try:
        pci, = struct.unpack_from('<I', device, 12)
        ip = struct.unpack_from('<II', device, 84)
        if ip != (10,3) or pci not in (0x73df, 0x164e):
            raise RuntimeError(f'{node}: unexpected PCI {pci:#x}, GFX {ip}')
        print(f'{node} PCI {pci:#x} GFX10.3', flush=True)
        checked(allocate, dev, 0x260000+size(256,256,4,1), 1|2|8|16, c.addressof(slab))
        try:
            exercise(dev, slab, node)
        finally:
            checked(free, dev, c.addressof(slab))
    finally:
        checked(close, dev)

offline()
if args.run:
    nodes = ['/dev/dri/renderD128','/dev/dri/renderD129'] if args.all_gpus else [os.getenv('AMDGPU_RENDER_NODE','/dev/dri/renderD128')]
    journal = ['journalctl','-k','--no-pager','--show-cursor']
    cursor = subprocess.check_output(journal+['-n','1'], text=True).split('-- cursor: ')[1].strip()
    try:
        for node in nodes:
            live(node)
    finally:
        log = subprocess.check_output(journal+['--after-cursor',cursor], text=True)
        faults = [line for line in log.splitlines() if re.search(r'amdgpu.*(fault|timeout|reset|hang|error)|GPU fault|ring .*timeout',line,re.I)]
        if faults:
            raise RuntimeError('\n'.join(faults))
        print('Kernel journal: zero GPU faults')
PY
