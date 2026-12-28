#!/usr/bin/env bash
# Offline by default. --run [--all-gpus] submits native Wave32 kernels on GFX10.3.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
export SAPPHIRE=${SAPPHIRE:-./sapphire}
"$SAPPHIRE" check --contracts --check-unemitted --std-pin --pin-safe \
	--target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 std/gpu/amd/rt.hydro | sed '/^\[PROVEN/d'
exec python3 - "$@" <<'PY'
import argparse
import os
import platform
import re
import statistics
import struct
import subprocess
import tempfile
import time
from pathlib import Path

parser = argparse.ArgumentParser(prog='tests/test_amd_rt_bvh.sh', allow_abbrev=False)
parser.add_argument('--run', action='store_true')
parser.add_argument('--all-gpus', action='store_true')
args = parser.parse_args()
if args.all_gpus and not args.run:
    parser.error('--all-gpus requires --run')

sap = os.environ['SAPPHIRE']
mc = ['llvm-mc', '-triple=amdgcn', '-mcpu=gfx1031']
abi = 'aapcs64' if platform.machine() == 'aarch64' else 'sysv_x64'
pack = struct.pack
# Overlapping, deliberately out of depth order. Subpixel offsets avoid edge ties.
triangles = [((x, y, z), (x+36, y, z), (x, y+36, z))
             for x, y, z in [(2, 2, 7), (26, 4, 3), (4, 25, 5), (24, 24, 1)]]
children = [16 + 8*i for i in range(4)]
bounds = [tuple(map(min, zip(*t))) + tuple(map(max, zip(*t))) for t in triangles]
registers = [(16, 4, 8), (24, 4, 8), (0, 0, 0), (252, 244, 100)]
invalid = [(253, 0, 0), (0, 245, 0), (0, 0, 2), (0, 0, 104)]


def build(tmp, name, source):
    path = tmp / name
    path.with_suffix('.asm').write_text(source)
    subprocess.run([sap, 'build', '-t', abi, path.with_suffix('.asm'), '-o', path], check=True)
    path.chmod(0o700)
    return path


def fixture(tmp):
    # Execute the module, not a parallel host-side encoder. Its output becomes the GPU upload.
    ids = pack('<4I', *children)
    boxes = b''.join(pack('<6f', *b) for b in bounds)
    vertices = [b''.join(pack('<3f', *v) for v in t) for t in triangles]
    (tmp/'input').write_bytes(ids + boxes + b''.join(vertices))
    calls = ''
    for i in range(4):
        calls += f'''
		addr.near @a0, output
		a0 += {128+64*i}
		addr.near @a1, input_data
		a1 += {112+36*i}
		a2 = {i}
		a3 = 17
		invoke rt.pack_tri0
'''
    for i, (dst, addr, resource) in enumerate(registers + invalid):
        calls += f'''
		a0 = {dst}
		a1 = {addr}
		a2 = {resource}
		invoke rt.enc_bvh64_intersect_ray
		addr.near @ptr_out, output
		mem64[ptr_out + {400+8*i}] = result
'''
    size = 400 + 8*(len(registers)+len(invalid))
    program = build(tmp, 'fixture', f'''import "std/elf64_exe.asm" as elf
import "std/os/linux.asm" as linux
import "std/gpu/amd/rt.hydro" as rt
org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=file_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, ptr_out @ abi.t0, result @ abi.ret0
		addr.near @a0, output
		addr.near @a1, input_data
		a2 := a1
		a2 += 16
		invoke rt.pack_box32
		addr.near @a0, output
		a0 += 384
		invoke rt.make_bvh_srsrc
{calls}
		a0 = 1
		addr.near @a1, output
		a2 = {size}
		invoke linux.write_all
		a0 = 0
		if result <s 0 then
			a0 = 1
		end
		invoke linux.exit
	end
emit rt.text
emit linux.text
align 4
input_data: incbin "{tmp}/input"
align 4096
text_end:
output: fill {size}, 0xcd
file_end:
''')
    data = subprocess.check_output([program])
    expected = ids + boxes + bytes(16)
    for i, v in enumerate(vertices):
        expected += v + pack('<12xII4xI', i, 17, 9)
    expected += pack('<4I', 0, 0x80000000, 0xffffffff, 0x810003ff)
    if len(data) != size or data[:400] != expected or any(data[400+8*len(registers):]):
        raise SystemExit('BVH node, descriptor or invalid register rejection mismatch')
    instructions = [f'image_bvh64_intersect_ray v[{d}:{d+3}], v[{a}:{a+11}], s[{s}:{s+3}]'
                    for d, a, s in registers]
    encoded = subprocess.check_output(mc+['-show-encoding'], input='\n'.join(instructions)+'\n', text=True)
    oracle = bytes(int(x, 16) for x in re.findall(r'0x[0-9a-f]{2}', encoded))
    actual = data[400:400+8*len(registers)]
    dis = subprocess.check_output(mc+['-disassemble'], input=' '.join(map(hex, actual))+'\n', text=True)
    if oracle != actual or dis.split() != ' '.join(instructions).split():
        raise SystemExit(f'MIMG mismatch: {actual.hex()} vs {oracle.hex()}\n{dis}')
    return data


# s[0:1] = output, s[2:3] = BVH VA, s[4:5] = VA >> 3, s[8:11] = BVH descriptor.
# s12 = grid step, s13 = width. One 32-lane group per horizontal tile.
primary = '''
s_lshl_b32 s19, s16, 5
v_add_nc_u32 v0, s19, v0
s_mul_i32 s19, s17, s13
v_add_nc_u32 v1, s19, v0
v_lshlrev_b32 v1, 4, v1
v_cvt_f32_u32 v7, v0
v_cvt_f32_u32 v8, s17
v_add_f32 v7, 0x3ec00000, v7
v_add_f32 v8, 0.5, v8
v_mul_f32 v7, s12, v7
v_mul_f32 v8, s12, v8
v_mov_b32 v9, 0
v_mov_b32 v10, 0
v_mov_b32 v11, 0
v_mov_b32 v12, 1.0
v_mov_b32 v6, 0x41800000
v_mov_b32 v20, -1
v_mov_b32 v22, 0
v_mov_b32 v23, 0
'''
store = '''
v_mov_b32 v21, v6
global_store_dwordx4 v1, v[20:23], s[0:1]
s_endpgm
'''


def hardware(data, trace):
    box, tri = struct.unpack_from('<QQ', data, 400)
    code = f'''
v_mov_b32 v13, 0x7f800000
v_mov_b32 v14, 0x7f800000
v_mov_b32 v15, 1.0
s_or_b32 s19, s4, 5
v_mov_b32 v4, s19
v_mov_b32 v5, s5
.quad {box:#x}
s_waitcnt vmcnt(0)
'''
    if trace:
        code += 'global_store_dwordx4 v1, v[16:19], s[6:7]\n'
    # Never follow a miss. Accept only this scene's aligned, in-range TRI0 offsets.
    for child in range(16, 20):
        code += f'''
v_add_nc_u32 v2, -16, v{child}
v_and_b32 v3, 0xffffffe7, v2
v_cmp_eq_u32 vcc_lo, 0, v3
s_and_saveexec_b32 s20, vcc_lo
s_cbranch_execz skip{child}
v_mov_b32 v5, 0
v_add_co_u32 v4, vcc_lo, s4, v{child}
v_add_co_ci_u32 v5, vcc_lo, s5, v5, vcc_lo
.quad {tri:#x}
s_waitcnt vmcnt(0)
v_rcp_f32 v25, v25
v_mul_f32 v24, v24, v25
v_mul_f32 v26, v26, v25
v_mul_f32 v27, v27, v25
v_lshrrev_b32 v2, 3, v2
v_cmp_lt_f32 vcc_lo, v24, v6
v_cndmask_b32 v6, v6, v24, vcc_lo
v_cndmask_b32 v20, v20, v2, vcc_lo
v_cndmask_b32 v22, v22, v26, vcc_lo
v_cndmask_b32 v23, v23, v27, vcc_lo
skip{child}:
s_mov_b32 exec_lo, s20
'''
    return code


def software():
    # Unrolled Moller-Trumbore. Load the same four leaves, with no box culling.
    lines = []
    def cross(dst, a, b):
        for i in range(3):
            j, k = (i+1)%3, (i+2)%3
            lines.extend([f'v_mul_f32 v{dst+i}, v{a+j}, v{b+k}',
                          f'v_fma_f32 v{dst+i}, -v{a+k}, v{b+j}, v{dst+i}'])
    def dot(dst, a, b):
        lines.append(f'v_mul_f32 v{dst}, v{a}, v{b}')
        for i in (1, 2):
            lines.append(f'v_fma_f32 v{dst}, v{a+i}, v{b+i}, v{dst}')
    for n in range(4):
        lines.extend([f's_load_dwordx16 s[24:39], s[2:3], {128+64*n}', 's_waitcnt lgkmcnt(0)'])
        for i in range(3):
            lines.extend([f'v_mov_b32 v2, s{24+i}',
                          f'v_sub_f32 v{13+i}, s{27+i}, v2',
                          f'v_sub_f32 v{16+i}, s{30+i}, v2',
                          f'v_sub_f32 v{24+i}, v{7+i}, v2'])
        cross(27, 10, 16)  # p = direction x e2
        cross(30, 24, 13)  # q = (origin - a) x e1
        dot(33, 13, 27)
        lines.append('v_rcp_f32 v33, v33')
        dot(34, 24, 27)
        dot(35, 10, 30)
        dot(36, 16, 30)
        lines.append(f'''
v_mul_f32 v34, v34, v33
v_mul_f32 v35, v35, v33
v_mul_f32 v36, v36, v33
v_add_f32 v37, v34, v35
v_cmp_ge_f32 vcc_lo, v34, 0
s_and_saveexec_b32 s20, vcc_lo
v_cmpx_ge_f32 v35, 0
v_cmpx_le_f32 v37, 1.0
v_cmpx_ge_f32 v36, 0
v_cmpx_lt_f32 v36, v6
v_mov_b32 v6, v36
v_mov_b32 v20, {n}
v_mov_b32 v22, v34
v_mov_b32 v23, v35
s_mov_b32 exec_lo, s20
''')
    return '\n'.join(lines)


def kernel(tmp, body):
    subprocess.run(mc+['-filetype=obj', '-o', tmp/'kernel.o'], input=primary+body+store, text=True, check=True)
    subprocess.run(['llvm-objcopy', '-O', 'binary', '-j', '.text', tmp/'kernel.o', tmp/'kernel'], check=True)
    return (tmp/'kernel').read_bytes()


warmup, rounds = 4, 21
schedule = [(64, 0), (64, 1)]
for pair in range(warmup + rounds):
    schedule.extend([(256, pair%2), (256, 1-pair%2)])


def host(tmp, data):
    # One resident slab: command stream, nodes, kernels, then disjoint readbacks.
    image = bytearray(4096) + data[:384]
    offsets = []
    for body in (hardware(data, True), hardware(data, False), software()):
        image.extend(bytes(-len(image) % 256))
        offsets.append(len(image))
        image.extend(kernel(tmp, body))
    image.extend(bytes(-len(image) % 4096))
    output = len(image)
    trace = output + 2*64**2*16
    bench = trace + 64**2*16
    image.extend(b'\xcd' * (bench-output + 2*256**2*16))
    (tmp/'image').write_bytes(image)
    jobs = ''
    for width, mode in schedule:
        entry = offsets[2 if mode else int(width == 256)]
        dest = (output if width == 64 else bench) + mode*width**2*16
        step, = struct.unpack('<I', pack('<f', 64/width))
        jobs += f'\tdword {entry}, {dest}, {step}, {width}\n'
    timestamps = 32*len(schedule)
    return build(tmp, 'live', f'''import "std/elf64_exe.asm" as elf
import "std/abi/drm.asm" as drm
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/gpu/types.asm" as gt
import "std/gpu/drm/amdgpu_rt.asm" as amd
import "std/gpu/amd/pm4.hydro" as pm4
import "std/gpu/amd/compute.hydro" as compute
org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=file_end)
_start:
	if_arch x86
		mov rsi, [rsp + 16]
	else
		ldr x1, [sp, #16]
	end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let cpu @ abi.s0, gpu @ abi.s1, job @ abi.s2, stamp @ abi.s3, desc @ abi.s4
		let tmp @ abi.t0, result @ abi.ret0
		addr.near @a0, device
		invoke amd.open_path
		if result ~= 0 then
			a0 = 20
			invoke linux.exit
		end
		addr.near @a0, device
		tmp:32 = mem32[a0 + amd.AmdgpuDevice.gfx_major]
		if tmp:32 ~= 10 then
			goto .unsupported
		end
		tmp:32 = mem32[a0 + amd.AmdgpuDevice.gfx_minor]
		if tmp:32 ~= 3 then
			goto .unsupported
		end
		movi @a1, {len(image)}
		a2 = gt.GPU_MEM_HOST_VISIBLE
		addr.near @a3, slab
		invoke amd.bo_alloc
		if result ~= 0 then
			a0 = 22
			invoke linux.exit
		end
		addr.near @tmp, slab
		cpu = mem64[tmp + gt.GpuSlab.cpu_va]
		gpu = mem64[tmp + gt.GpuSlab.gpu_va]
		a0 := cpu
		addr.near @a1, upload
		movi @a2, {len(image)}
		invoke mem.copy
		addr.near @desc, dispatch_desc
		movi @tmp, 4096
		tmp += gpu
		mem64[desc + compute.AmdCsDispatchDesc.buf_va + 8] = tmp
		tmp >>= 3
		mem64[desc + compute.AmdCsDispatchDesc.buf_va + 16] = tmp
		movi @tmp, {trace}
		tmp += gpu
		mem64[desc + compute.AmdCsDispatchDesc.buf_va + 24] = tmp
		addr.near @job, jobs
		addr.near @stamp, timestamps
		.next_job:
		tmp:32 = mem32[job]
		tmp += gpu
		mem64[desc + compute.AmdCsDispatchDesc.shader_gpu_va] = tmp
		tmp:32 = mem32[job + 4]
		tmp += gpu
		mem64[desc + compute.AmdCsDispatchDesc.buf_va] = tmp
		tmp = mem64[job + 8]
		mem64[desc + compute.AmdCsDispatchDesc.uniforms + 16] = tmp
		tmp >>= 32
		mem32[desc + compute.AmdCsDispatchDesc.grid_y] = tmp:32
		tmp >>= 5
		mem32[desc + compute.AmdCsDispatchDesc.grid_x] = tmp:32
		addr.near @a0, stream
		a1 := cpu
		a2 = 1024
		invoke pm4.init
		addr.near @a0, stream
		a1 := desc
		invoke compute.emit_dispatch
		if result == 0 then
			goto .bad_pm4
		end
		addr.near @a0, stream
		a1 = 64
		invoke pm4.emit_pad_align
		if result == 0 then
			goto .bad_pm4
		end
		a0 = 1
		a1 := stamp
		invoke linux.clock_gettime
		if result ~= 0 then
			goto .bad_clock
		end
		addr.near @a0, device
		a1 = drm.AMDGPU_HW_IP_COMPUTE
		a2 = 0
		a3 := gpu
		addr.near @tmp, stream
		a4 = mem64[tmp + pm4.AmdPm4Stream.dwords]
		a4 <<= 2
		a5 = 0
		invoke amd.submit_ib
		if result ~= 0 then
			a0 = 26
			invoke linux.exit
		end
		addr.near @a0, device
		a1 = drm.AMDGPU_HW_IP_COMPUTE
		a2 = 0
		a3 = mem64[a0 + amd.AmdgpuDevice.last_seq]
		a4 = mem64[stamp]
		a4 += 5
		movi @tmp, 1000000000
		a4 *= tmp
		tmp = mem64[stamp + 8]
		a4 += tmp
		invoke amd.wait_cs
		if result ~= 0 then
			a0 = 27
			invoke linux.exit
		end
		stamp += 16
		a0 = 1
		a1 := stamp
		invoke linux.clock_gettime
		if result ~= 0 then
			goto .bad_clock
		end
		stamp += 16
		job += 16
		addr.near @tmp, jobs_end
		if job <u tmp then
			goto .next_job
		end
		a0 = 1
		addr.near @a1, timestamps
		movi @a2, {timestamps}
		invoke linux.write_all
		if result <s 0 then
			goto .bad_write
		end
		a0 = 1
		movi @a1, {output}
		a1 += cpu
		movi @a2, {len(image)-output}
		invoke linux.write_all
		if result <s 0 then
			goto .bad_write
		end
		addr.near @a0, device
		addr.near @a1, slab
		invoke amd.bo_free
		if result ~= 0 then
			a0 = 29
			invoke linux.exit
		end
		addr.near @a0, device
		invoke amd.close
		a0 := result
		invoke linux.exit
		.unsupported:
		a0 = 21
		invoke linux.exit
		.bad_pm4:
		a0 = 24
		invoke linux.exit
		.bad_clock:
		a0 = 25
		invoke linux.exit
		.bad_write:
		a0 = 28
		invoke linux.exit
	end
emit mem.text
emit linux.text
emit linux.ipc
emit pm4.text
emit compute.text
emit amd.text
align 8
jobs:
{jobs}jobs_end:
align 4096
text_end:
device: fill amd.AmdgpuDevice.SIZE, 0
slab: fill gt.GpuSlab.SIZE, 0
stream: fill pm4.AmdPm4Stream.SIZE, 0
dispatch_desc:
	qword 0
	dword 40, 0, 32, 1, 1, 0, 0, 1
	fill 32, 0
	dword {', '.join(map(str, struct.unpack_from('<4I', data, 384)))}
	fill 16, 0
assert $ - dispatch_desc == compute.AmdCsDispatchDesc.SIZE
timestamps: fill {timestamps}, 0
upload: incbin "{tmp}/image"
file_end:
''')


def sub(a, b):
    return tuple(x-y for x, y in zip(a, b))


def dot(a, b):
    return sum(x*y for x, y in zip(a, b))


def cross(a, b):
    x, y, z = a
    u, v, w = b
    return y*w-z*v, z*u-x*w, x*v-y*u


def reference(origin):
    direction = (0, 0, 1)
    best = (0xffffffff, 16, 0, 0)
    for i, (a, b, c) in enumerate(triangles):
        e1, e2 = sub(b, a), sub(c, a)
        p = cross(direction, e2)
        det = dot(e1, p)
        if det == 0:
            continue
        delta = sub(origin, a)
        q = cross(delta, e1)
        u, v = dot(delta, p)/det, dot(direction, q)/det
        t = dot(e2, q)/det
        if u >= 0 and v >= 0 and u+v <= 1 and 0 <= t < best[1]:
            best = i, t, u, v
    return best


def verify(node, output, width):
    size = width**2*16
    hits = [0]*4
    errors = [0.0]*3
    for i in range(width**2):
        x, y = (i%width+.375)*64/width, (i//width+.5)*64/width
        if width == 64:
            boxes = sorted((b[2], child) for b, child in zip(bounds, children)
                           if b[0] <= x <= b[3] and b[1] <= y <= b[4])
            ids = tuple(c for _, c in boxes) + (0xffffffff,)*(4-len(boxes))
            actual = struct.unpack_from('<4I', output, 2*size+i*16)
            if actual != ids:
                raise SystemExit(f'{node} ray {i}: box {actual}, expected {ids}')
        expected = reference((x, y, 0))
        if expected[0] != 0xffffffff:
            hits[expected[0]] += 1
        for mode, label in enumerate(('hardware', 'software')):
            got = struct.unpack_from('<I3f', output, mode*size+i*16)
            delta = [abs(a-b) for a, b in zip(got[1:], expected[1:])]
            if got[0] != expected[0] or not all(d < 1e-5 for d in delta):
                raise SystemExit(f'{node} {label} {width} ray {i}: got {got}, expected {expected}')
            if not mode:
                errors = list(map(max, errors, delta))
    # Independent coverage check: each right triangle spans n+(n-1)+...+1 samples.
    # The far leaf loses two disjoint corners; the middle leaves lose one each.
    def area(side):
        n = side*width//64
        return n*(n+1)//2
    full = area(36)
    coverage = [full-area(10)-area(11), full-area(16), full-area(16), full]
    if hits != coverage:
        raise SystemExit(f'{node} {width}: reference coverage {hits}, expected {coverage}')
    print(f'{node}: {width**2} rays PASS both paths, hits={hits}, misses={width**2-sum(hits)}, '
          f'hardware max abs error t/u/v={errors}', flush=True)


def live(program, node):
    journal = ['journalctl', '-k', '--no-pager', '-o', 'cat']
    before = subprocess.check_output(journal+['-n', '1', '--show-cursor'], text=True)
    if '-- cursor: ' not in before:
        raise SystemExit('kernel journal unavailable')
    cursor = before.split('-- cursor: ')[-1].strip()
    run = subprocess.run([program, node], stdout=subprocess.PIPE)
    time.sleep(.25)
    log = subprocess.check_output(journal+['--after-cursor', cursor], text=True)
    faults = [line for line in log.splitlines() if re.search(
        r'GPU (fault|reset|hang)|page fault|ring .*timeout|amdgpu.*(fault|error|timeout)', line, re.I)]
    if faults:
        raise SystemExit(f'{node}: kernel faults: {faults}')
    if run.returncode:
        reason = {20:'open', 21:'not GFX10.3', 22:'allocation', 24:'PM4', 25:'clock',
                  26:'submit', 27:'wait', 28:'write', 29:'free'}.get(run.returncode, run.returncode)
        raise SystemExit(f'{node}: live host failed: {reason}')
    times = [[], []]
    for i, (width, mode) in enumerate(schedule):
        start, ns, end, stop = struct.unpack_from('<4Q', run.stdout, 32*i)
        elapsed = (end-start)*10**9 + stop-ns
        if elapsed <= 0:
            raise SystemExit(f'{node}: invalid timestamp pair')
        if width == 256:
            times[mode].append(elapsed/1000)
    output = memoryview(run.stdout)[32*len(schedule):]
    verify(node, output, 64)
    verify(node, output[3*64**2*16:], 256)
    hw, sw = (statistics.median(t[warmup:]) for t in times)
    print(f'{node}: {rounds} paired 65536-ray rounds, median submit-to-fence: '
          f'hardware {hw:.3f} us, software {sw:.3f} us, SW/HW {sw/hw:.3f}x; zero GPU faults')


with tempfile.TemporaryDirectory() as directory:
    tmp = Path(directory)
    imported = build(tmp, 'import_only', 'import "std/gpu/amd/rt.hydro" as rt\n')
    if imported.stat().st_size:
        raise SystemExit('rt.asm emitted bytes on import')
    program = host(tmp, fixture(tmp))
    print('PASS: BVH4 bytes, register bounds, gfx1031 llvm-mc encoding/disassembly and native kernels', flush=True)
    if args.run:
        nodes = ['/dev/dri/renderD128', '/dev/dri/renderD129'] if args.all_gpus else [
            os.environ.get('AMDGPU_RENDER_NODE', '/dev/dri/renderD128')]
        for node in nodes:
            live(program, node)
PY
