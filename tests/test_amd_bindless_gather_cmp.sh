#!/usr/bin/env bash
# Offline by default. --run submits the same verified code on Linux GFX10.3.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
exec python3 - "$@" <<'PY'
import argparse
import os
import platform
import re
import shutil
import statistics
import struct
import subprocess
import tempfile
from pathlib import Path

parser = argparse.ArgumentParser(prog='tests/test_amd_bindless_gather_cmp.sh', allow_abbrev=False)
parser.add_argument('--run', action='store_true', help='verify GPU readback and benchmark submit through fence')
parser.add_argument('--all-gpus', action='store_true', help='run both renderD128 and renderD129')
args = parser.parse_args()
if args.all_gpus and not args.run:
    parser.error('--all-gpus requires --run')

GATHER = 'GATHER_BINDLESS_2D'
SAMPLE_C = 'SAMPLE_C_BINDLESS_2D'
GATHER_C = 'GATHER_C_BINDLESS_2D'
SAMPLE = 'SAMPLE_BINDLESS_2D'
MIMG = {GATHER: (0xf11c0008, 'image_gather4_lz'), SAMPLE: (0xf09c0f08, 'image_sample_lz'),
        SAMPLE_C: (0xf0bc0f08, 'image_sample_c_lz'), GATHER_C: (0xf13c0108, 'image_gather4_c_lz')}
NONUNIFORM = 1
WAVE = 32
GROUPS = 1024
WARMUP, ROUNDS = 5, 31
# Choose bytes with identical float32 results for n/255 and n*float32(1/255).
rgba = [tuple(base + i for base in (32, 64, 80, 128)) for i in range(16)]
depth = [(i + 1) / 16 for i in range(16)]
reference = 0.375
# (u,v)=(1/2,1/4): BL, BR, TR, TL. Include equality in both strict compares.
footprint = (5, 6, 2, 1)
taps = [((i % 4 + .5) / 4, (i // 4 + .5) / 4) for i in footprint]


def bits(x):
    return struct.unpack('<I', struct.pack('<f', x))[0]


def record(op, dst=0, x=0, y=0, imm=0, flags=0):
    return f'\tword shir.SH_OP_{op}, {flags}\n\tdword {dst}, {x}, {y}, {imm}\n'


class Program:
    def __init__(self, name, shift=4):
        self.name = name
        self.stride = 1 << shift
        self.ops = []
        self.images = []
        self.expected = [[] for _ in range(WAVE)]
        self.next_reg = 0
        lane = self.emit('MOV_SYS', 'shir.SH_SYS_GLOBAL_ID_X')
        offset = self.emit('SHL_U32_IMM', lane, imm=shift)
        low = self.emit('LOAD_PC_U32', 0xffffffff)
        self.high = self.emit('LOAD_PC_U32', 0xffffffff, imm=4)
        self.low = self.emit('ADD_U32', low, offset)
        self.tex = self.emit('MOV_IMM', imm=0)
        self.shadow = self.emit('MOV_IMM', imm=1)
        self.less = self.emit('MOV_IMM', imm=2)
        self.ref = self.emit('MOV_IMM', imm=bits(reference))
        if name == 'verify':
            self.parity = self.emit('AND_U32_IMM', lane, imm=1)
            self.sampler = self.emit('AND_U32_IMM', self.emit('SHR_U32_IMM', lane, imm=1), imm=1)
            self.compare = self.emit('ADD_U32_IMM', self.sampler, imm=2)

    def emit(self, op, x=0, y=0, imm=0, flags=0):
        dst = self.next_reg
        self.next_reg += 4 if op in MIMG else 1
        self.ops.append(record(op, dst, x, y, imm, flags))
        return dst

    def image(self, op, channel=0, divergent=False, uv=(.5, .25), point=False):
        u, v = (self.emit('MOV_IMM', imm=bits(c)) for c in uv)
        if op in (SAMPLE_C, GATHER_C):
            tex = self.shadow
            sampler = self.compare if divergent else (self.tex if point else self.less)
            flags = self.ref << 4
        else:
            tex = self.parity if divergent else self.tex
            sampler = self.sampler if divergent else self.tex
            flags = channel << 1
        if divergent:
            flags |= NONUNIFORM
        word, mnemonic = MIMG[op]
        if op == GATHER:
            word |= 0x100 << channel
        self.images.append((word, mnemonic, divergent))
        return self.emit(op, u, v, tex | sampler << 16, flags)

    def store(self, reg, values):
        offset = len(self.expected[0]) * 4
        if offset + 4 > self.stride:
            raise ValueError('output exceeds lane stride')
        self.ops.append(record('STORE_BDA_U32', reg, self.low, self.high, offset))
        for lane, row in enumerate(self.expected):
            row.append(bits(values(lane)))


def programs():
    verify = Program('verify', 8)
    for divergent in (False, True):
        for channel in range(4):
            result = verify.image(GATHER, channel, divergent)
            for j, i in enumerate(footprint):
                def color(lane):
                    if divergent and lane & 1:
                        return (depth[i], 0, 0, 1)[channel]
                    return rgba[i][channel] / 255
                verify.store(result + j, color)
        pcf = verify.image(SAMPLE_C, divergent=divergent)
        shadow = verify.image(GATHER_C, divergent=divergent)

        def compare(lane, i):
            return reference > depth[i] if divergent and lane & 2 else reference < depth[i]

        # A comparison sample has one meaningful scalar, a gather has four.
        verify.store(pcf, lambda lane: sum(compare(lane, i) for i in footprint) / 4)
        for j, i in enumerate(footprint):
            verify.store(shadow + j, lambda lane: compare(lane, i))

    gather, samples = Program('gather'), Program('4x sample')
    result = gather.image(GATHER)
    for j, i in enumerate(footprint):
        gather.store(result + j, lambda lane: rgba[i][0] / 255)
        samples.store(samples.image(SAMPLE, uv=taps[j]), lambda lane: rgba[i][0] / 255)
    pcf, points = Program('PCF'), Program('4x point shadow')
    expected = sum(reference < depth[i] for i in footprint) / 4
    pcf.store(pcf.image(SAMPLE_C), lambda lane: expected)
    a, b, c, d = [points.image(SAMPLE_C, uv=uv, point=True) for uv in taps]
    total = points.emit('FADD', points.emit('FADD', a, b), points.emit('FADD', c, d))
    points.store(points.emit('FMUL', total, points.emit('MOV_IMM', imm=bits(.25))), lambda lane: expected)
    return [verify, gather, samples, pcf, points]


def lowering(cases):
    invalid = ''.join(record(op, 8, 1, 2, 3 | 4 << 16, flags) for op, flags in
                      [(GATHER, 8), (GATHER, 0x8001)] +
                      [(op, 0x51 | flag) for op in (SAMPLE_C, GATHER_C) for flag in (2, 4, 8)])
    tables = ''.join(''.join(p.ops) + record('END') for p in cases)
    count = max(len(p.ops) + 1 for p in cases)
    return f'''import "std/elf64_exe.asm" as elf
import "std/os/linux.asm" as linux
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/amd/rdna_v2.hydro" as rdna2
assert shir.SH_OP_GATHER_BINDLESS_2D == 130
assert shir.SH_OP_SAMPLE_C_BINDLESS_2D == 131
assert shir.SH_OP_GATHER_C_BINDLESS_2D == 132
assert shir.SH_FLG_NONUNIFORM == {NONUNIFORM}
org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=file_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let item @ abi.s0, desc @ abi.s1, res @ abi.ret0, tmp @ abi.t0
		addr.near @item, invalid_ops
		addr.near @desc, lower_desc
		.new_program:
		addr.near @a0, ir
		addr.near @a1, storage
		a2 = {count}
		a3 = shir.SH_STAGE_COMPUTE
		invoke shir.init_v2
		addr.near @a0, ir
		tmp = {WAVE}
		mem32[a0 + shir.ShaderIr2.local_x] = tmp:32
		.next_op:
		addr.near @a0, ir
		a1 := item
		invoke shir.emit_v2
		addr.near @tmp, valid_ops
		if item <u tmp then
			if res ~= 0 then
				a0 = 10
				invoke linux.exit
			end
			item += shir.ShaderIrOp2.SIZE
			goto .next_op
		end
		if res ~= 1 then
			a0 = 11
			invoke linux.exit
		end
		tmp:32 = mem16[item + shir.ShaderIrOp2.op]
		item += shir.ShaderIrOp2.SIZE
		if tmp:32 ~= shir.SH_OP_END then
			goto .next_op
		end
		addr.near @tmp, ir
		mem64[desc + shir.ShaderLowerDesc.ir_ptr] = tmp
		addr.near @tmp, output
		mem64[desc + shir.ShaderLowerDesc.out_buf] = tmp
		movi @tmp, {256 * count}
		mem64[desc + shir.ShaderLowerDesc.out_cap] = tmp
		addr.near @tmp, scratch
		mem64[desc + shir.ShaderLowerDesc.scratch] = tmp
		movi @tmp, {64 * count}
		mem64[desc + shir.ShaderLowerDesc.scratch_bytes] = tmp
		addr.near @tmp, artifact
		mem64[desc + shir.ShaderLowerDesc.artifact] = tmp
		a0 := desc
		invoke rdna2.lower_v2
		if res <=s 0 then
			a0 = 12
			invoke linux.exit
		end
		addr.near @tmp, ir
		tmp:32 = mem32[tmp + shir.ShaderIr2.spill_bytes]
		if tmp:32 ~= 0 then
			a0 = 13
			invoke linux.exit
		end
		a2 := res
		addr.near @a1, size_header
		mem64[a1] = a2
		a2 += 8
		a0 = 1
		invoke linux.write_all
		if res <s 0 then
			a0 = 14
			invoke linux.exit
		end
		addr.near @tmp, tables_end
		if item <u tmp then
			goto .new_program
		end
		a0 = 0
		invoke linux.exit
	end
emit shir.text
emit rdna2.text
emit linux.text
align 4096
text_end:
invalid_ops:
{invalid}valid_ops:
{tables}tables_end:
align 8
ir: fill shir.ShaderIr2.SIZE, 0
lower_desc: fill shir.ShaderLowerDesc.SIZE, 0
artifact: fill shir.ShaderArtifact.SIZE, 0
storage: fill {count} * shir.ShaderIrOp2.SIZE, 0
align 8
scratch: fill {64 * count}, 0
size_header: qword 0
output: fill {256 * count}, 0
file_end:
'''


def execute(tmp, source, abi, errors):
    path = tmp / abi
    asm = path.with_suffix('.asm')
    asm.write_text(source)
    subprocess.run([os.environ.get('SAPPHIRE', './sapphire'), 'build', '-t', abi, asm, '-o', path], check=True)
    path.chmod(0o700)
    machine = 'x86_64' if abi == 'sysv_x64' else 'aarch64'
    cmd = [] if machine == platform.machine() else ['qemu-' + machine]
    run = subprocess.run([*cmd, path], stdout=subprocess.PIPE)
    if run.returncode:
        raise SystemExit(f'{abi}: {errors.get(run.returncode, "execution failed")} ({run.returncode})')
    return run.stdout


def offline(tmp, cases):
    source = lowering(cases)
    errors = {10: 'emit_v2 accepted reserved flags', 11: 'emit_v2 rejected valid IR',
              12: 'rdna2.lower_v2 failed', 13: 'unexpected spills', 14: 'write failed'}
    data = execute(tmp, source, 'sysv_x64', errors)
    if data != execute(tmp, source, 'aapcs64', errors):
        raise SystemExit('sysv_x64 and aapcs64 produced different RDNA2 binaries')
    llvm = shutil.which('llvm-mc')
    for p in cases:
        size, = struct.unpack_from('<Q', data)
        p.code, data = data[8:8+size], data[8+size:]
        if not size or size % 256 or len(p.code) != size:
            raise SystemExit(f'{p.name}: invalid RDNA2 code length {size}')
        words = struct.unpack(f'<{size//4}I', p.code)
        images = [i for i, w in enumerate(words) if w >> 26 == 0x3c]
        if [words[i] for i in images] != [w for w, _, _ in p.images]:
            raise SystemExit(f'{p.name}: unexpected MIMG sequence {[hex(words[i]) for i in images]}')
        start = 0
        for i, (_, name, divergent) in zip(images, p.images):
            operand = words[i+1]
            if operand & 0xffff00ff != 0x020e00f4 or not 4 <= (operand >> 8 & 255) <= 240:
                raise SystemExit(f'{p.name}: invalid {name} operands {operand:#010x}')
            if (0xbe863c6a in words[start:i]) != divergent:
                raise SystemExit(f'{p.name}: wrong waterfall mode at {name} dword {i}')
            start = i + 2
        if llvm:
            dis = subprocess.run([llvm, '-triple=amdgcn', '-mcpu=gfx1031', '-disassemble'],
                                 input=' '.join(map(hex, p.code)), text=True, capture_output=True)
            if dis.returncode or dis.stderr or re.findall(r'\bimage_\w+', dis.stdout) != [m for _, m, _ in p.images]:
                raise SystemExit(f'{p.name}: gfx1031 disassembly mismatch: {dis.stderr or dis.stdout}')
    if data:
        raise SystemExit('trailing shader data')
    print('PASS: identical x64/a64 code, MIMG operands, waterfall modes and invalid flags' +
          ('; gfx1031 disassembly verified' if llvm else '; llvm-mc unavailable'), flush=True)


def live_source(tmp, node, cases, schedule):
    # Single VM_ALWAYS_VALID slab. Keep the heap, push constants, images,
    # command buffer, verified shader code and per-kernel outputs disjoint.
    image = bytearray(0x12000)
    for i, (fmt, select) in enumerate(((56, 0xfac), (22, 0x204))):
        # GFX10.3 linear 2D T# (textures.asm), 256-byte rows; VA patched below.
        struct.pack_into('<8I', image, 32*i, 0, 3 << 30 | fmt << 20, 0x8000c000,
                         0x90000000 | select, 63, 4 << 20, 0, 0)
    for i, (color, z) in enumerate(zip(rgba, depth)):
        offset = (i // 4) * 256 + (i % 4) * 4
        struct.pack_into('<4B', image, 0x10400 + offset, *color)
        struct.pack_into('<f', image, 0x10800 + offset, z)
    # Clamp-to-edge; point LESS/GREATER, linear LESS/GREATER. Ordinary
    # sample and gather ignore DEPTH_COMPARE_FUNC.
    for i, func in enumerate((1, 4, 1, 4)):
        struct.pack_into('<4I', image, 0x10000 + 16*i, 0x10000092 | func << 12,
                         0, 0x00500000 if i >= 2 else 0, 0)
    for p in cases:
        p.entry = len(image)
        image.extend(p.code)
    output = len(image)
    for i, p in enumerate(cases):
        p.groups = 1 if i == 0 else GROUPS
        p.offset = len(image) - output
        image.extend(b'\xcd' * (p.groups * WAVE * p.stride))
    (tmp / 'upload.bin').write_bytes(image)
    jobs = ''.join(f'\tdword {p.entry}, {output+p.offset}, {p.groups}\n' for p in schedule)
    path = ', '.join(map(str, os.fsencode(node) + b'\0'))
    return f'''import "std/elf64_exe.asm" as elf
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
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let cpu @ abi.s0, gpu @ abi.s1, job @ abi.s2, stamp @ abi.s3, desc @ abi.s4
		let tmp @ abi.t0, other @ abi.t1, res @ abi.ret0
		addr.near @a0, device
		addr.near @a1, render_path
		invoke amd.open_path
		if res ~= 0 then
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
		if res ~= 0 then
			a0 = 22
			invoke linux.exit
		end
		addr.near @tmp, slab
		cpu = mem64[tmp + gt.GpuSlab.cpu_va]
		gpu = mem64[tmp + gt.GpuSlab.gpu_va]
		// BDA adds the lane offset to the low word only.
		movi @tmp, {len(image)-1}
		tmp:32 += gpu:32
		if tmp:32 <u gpu:32 then
			a0 = 23
			invoke linux.exit
		end
		a0 := cpu
		addr.near @a1, upload
		movi @a2, {len(image)}
		invoke mem.copy
		movi @tmp, 0x10400
		tmp += gpu
		tmp >>= 8
		mem32[cpu] = tmp:32
		tmp += 4
		mem32[cpu + 32] = tmp:32
		tmp >>= 32
		mem8[cpu + 4] = tmp:32
		mem8[cpu + 36] = tmp:32
		addr.near @desc, dispatch_desc
		mem64[desc + compute.AmdCsDispatchDesc.buf_va] = gpu
		movi @tmp, 0x10100
		tmp += gpu
		mem64[desc + compute.AmdCsDispatchDesc.buf_va + 8] = tmp
		// The lowering uses fixed scratch VGPRs v244..v251.
		tmp = 256
		mem32[desc + compute.AmdCsDispatchDesc.vgprs] = tmp:32
		tmp = {WAVE}
		mem32[desc + compute.AmdCsDispatchDesc.local_x] = tmp:32
		tmp = 1
		mem32[desc + compute.AmdCsDispatchDesc.local_y] = tmp:32
		mem32[desc + compute.AmdCsDispatchDesc.local_z] = tmp:32
		mem32[desc + compute.AmdCsDispatchDesc.grid_y] = tmp:32
		mem32[desc + compute.AmdCsDispatchDesc.grid_z] = tmp:32
		addr.near @job, jobs
		addr.near @stamp, timestamps
		.next_job:
		tmp:32 = mem32[job]
		tmp += gpu
		mem64[desc + compute.AmdCsDispatchDesc.shader_gpu_va] = tmp
		tmp:32 = mem32[job + 4]
		tmp += gpu
		movi @other, 0x10100
		other += cpu
		mem64[other] = tmp
		tmp:32 = mem32[job + 8]
		mem32[desc + compute.AmdCsDispatchDesc.grid_x] = tmp:32
		addr.near @a0, stream
		movi @a1, 0x11000
		a1 += cpu
		a2 = 1024
		invoke pm4.init
		addr.near @a0, stream
		a1 := desc
		invoke compute.emit_dispatch
		if res == 0 then
			goto .bad_pm4
		end
		addr.near @a0, stream
		a1 = 64
		invoke pm4.emit_pad_align
		if res == 0 then
			goto .bad_pm4
		end
		a0 = 1
		a1 := stamp
		invoke linux.clock_gettime
		if res ~= 0 then
			goto .bad_clock
		end
		addr.near @a0, device
		a1 = drm.AMDGPU_HW_IP_COMPUTE
		a2 = 0
		movi @a3, 0x11000
		a3 += gpu
		addr.near @tmp, stream
		a4 = mem64[tmp + pm4.AmdPm4Stream.dwords]
		a4 <<= 2
		a5 = 0
		invoke amd.submit_ib
		if res ~= 0 then
			a0 = 26
			invoke linux.exit
		end
		addr.near @a0, device
		a1 = drm.AMDGPU_HW_IP_COMPUTE
		a2 = 0
		a3 = mem64[a0 + amd.AmdgpuDevice.last_seq]
		// WAIT_CS takes an absolute CLOCK_MONOTONIC deadline.
		a4 = mem64[stamp]
		a4 += 5
		movi @tmp, 1000000000
		a4 *= tmp
		invoke amd.wait_cs
		if res ~= 0 then
			a0 = 27
			invoke linux.exit
		end
		stamp += 16
		a0 = 1
		a1 := stamp
		invoke linux.clock_gettime
		if res ~= 0 then
			goto .bad_clock
		end
		stamp += 16
		job += 12
		addr.near @tmp, jobs_end
		if job <u tmp then
			goto .next_job
		end
		a0 = 1
		addr.near @a1, timestamps
		movi @a2, {32*len(schedule)}
		invoke linux.write_all
		if res <s 0 then
			goto .bad_write
		end
		a0 = 1
		movi @a1, {output}
		a1 += cpu
		movi @a2, {len(image)-output}
		invoke linux.write_all
		if res <s 0 then
			goto .bad_write
		end
		addr.near @a0, device
		addr.near @a1, slab
		invoke amd.bo_free
		if res ~= 0 then
			a0 = 29
			invoke linux.exit
		end
		addr.near @a0, device
		invoke amd.close
		a0 := res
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
render_path: byte {path}
align 4
jobs:
{jobs}jobs_end:
align 4096
text_end:
device: fill amd.AmdgpuDevice.SIZE, 0
slab: fill gt.GpuSlab.SIZE, 0
stream: fill pm4.AmdPm4Stream.SIZE, 0
dispatch_desc: fill compute.AmdCsDispatchDesc.SIZE, 0
timestamps: fill {32*len(schedule)}, 0
upload: incbin "{tmp}/upload.bin"
file_end:
'''


def live(tmp, node, cases):
    print(f'{node}: GFX10.3 compute', flush=True)
    schedule = [cases[0]]
    for i in range(WARMUP + ROUNDS):
        schedule.extend(cases[1:] if i % 2 == 0 else cases[:0:-1])
    errors = {20: 'open_path failed', 21: 'not GFX10.3', 22: 'bo_alloc failed',
              23: 'slab crosses 4 GiB boundary', 24: 'PM4 emission failed', 25: 'clock_gettime failed',
              26: 'submit_ib failed', 27: 'wait_cs failed or timed out', 28: 'readback write failed',
              29: 'bo_free failed'}
    abi = 'aapcs64' if platform.machine() == 'aarch64' else 'sysv_x64'
    data = execute(tmp, live_source(tmp, node, cases, schedule), abi, errors)
    times = {p: [] for p in cases}
    for i, p in enumerate(schedule):
        sec, ns, end_sec, end_ns = struct.unpack_from('<4Q', data, i*32)
        times[p].append(((end_sec-sec)*1_000_000_000 + end_ns-ns) / 1000)
    output = memoryview(data)[32*len(schedule):]
    for p in cases:
        for lane in range(p.groups * WAVE):
            row = p.expected[lane % WAVE]
            actual = struct.unpack_from(f'<{len(row)}I', output, p.offset + lane*p.stride)
            if actual != tuple(row):
                j = next(j for j, (a, b) in enumerate(zip(actual, row)) if a != b)
                raise SystemExit(f'{node}: {p.name} lane {lane} word {j}: got {actual[j]:#010x}, expected {row[j]:#010x}')
    print(f'{node}: PASS bit-exact gather and shadow readback; {GROUPS*WAVE} lanes, {ROUNDS} paired dispatches (median submit to fence)')
    for pair in (cases[1:3], cases[3:5]):
        print('  ' + ' vs '.join(f'{p.name}: {statistics.median(times[p][WARMUP:]):.3f} us' for p in pair))


with tempfile.TemporaryDirectory(prefix='amd_bindless_') as directory:
    tmp = Path(directory)
    cases = programs()
    offline(tmp, cases)
    if args.run:
        nodes = ['/dev/dri/renderD128', '/dev/dri/renderD129'] if args.all_gpus else [
            os.environ.get('AMDGPU_RENDER_NODE', '/dev/dri/renderD128')]
        for node in nodes:
            live(tmp, node, cases)
PY
