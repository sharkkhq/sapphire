#!/usr/bin/env bash
# Offline by default. --run [--all-gpus] verifies Bifrost readback and times submit through fence.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
run=0
all=0
for arg in "$@"; do
	case "$arg" in
		--run) run=1 ;;
		--all-gpus) all=1 ;;
		*) echo "usage: $0 [--run [--all-gpus]]" >&2; exit 2 ;;
	esac
done
if ((all && !run)); then echo '--all-gpus requires --run' >&2; exit 2; fi
tmp=$(mktemp -d)
trap 'rm -f "$tmp"/{probe.hydro,probe.asm,host.asm,host}; rmdir "$tmp"' EXIT
sap=${SAPPHIRE:-./sapphire}
cat > "$tmp/probe.hydro" <<'HYDRO'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bf
import "std/bifrost/drivers/amd.asm" as drv
import "std/os/time.asm" as clock
import "std/mem.hydro" as mem

region text
function launch(dev: *bt.Device, ib: *bt.Buffer, job: *bt.Dispatch, wide: bool, elapsed: *u64, indirect: u64): i32
	local cmd: bt.Cmd
	local fence: bt.Fence
	if bf.begin(dev, &cmd, ib) ~= bt.OK then return 20 end
	if bf.dispatch(&cmd, job) ~= bt.OK then return 21 end
	if indirect ~= 0 then
		if bf.dispatch_indirect(&cmd, indirect, 0) ~= bt.OK then return 29 end
	end
	if bf.finish(&cmd) ~= bt.OK then return 22 end
	// Walk type-3 packets, not payload words. Check CS_W32_EN before submission.
	local words = ib.cpu_va as *const u32
	local at: usize = 0
	local found = false
	local replay = false
	local resources: u32 = 0
	local count = (cmd.cursor >> 2) as usize
	while at < count do
		local header = words[at]
		if (header >> 30) ~= 3 then return 23 end
		local size = (((header >> 16) & 16383) + 2) as usize
		if header == 0xffff1000 then size = 1 end
		if at + size > count then return 23 end
		local op = (header >> 8) & 255
		// SET_SH_REG(COMPUTE_PGM_RSRC1): identical pipeline, identical VGPR encoding.
		if op == 0x76 and size >= 3 and words[at + 1] == 0x212 then
			if found and resources ~= words[at + 2] then return 30 end
			resources = words[at + 2]
		end
		if op == 0x15 or op == 0x16 then
			if (op == 0x15 and size ~= 5) or (op == 0x16 and size ~= 3) then return 23 end
			if ((words[at + size - 1] & 0x8000) == 0) ~= wide then return 24 end
			if op == 0x15 then found = true else replay = true end
		end
		at = at + size
	end
	if not found or resources == 0 or replay ~= (indirect ~= 0) then return 23 end
	local start = clock.clock_monotonic_ns()
	if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 25 end
	if bf.wait(dev, &fence, 5000000000) ~= bt.OK then return 26 end
	local stop = clock.clock_monotonic_ns()
	if start == 0 or stop <= start then return 27 end
	elapsed[0] = stop - start
	return 0
end

export function run(path: u64, arena: u64, verify: u64, verify_len: u64, bench: u64, bench_len: u64): i32
	local dev: bt.Device
	local ops: bt.DriverOps
	drv.get_ops(&ops)
	local dd: bt.DeviceDesc = { kind = bt.BACKEND_AMD, flags = bt.DEV_FLAG_VALIDATE_PM4, path_cstr = path, mem = arena, mem_bytes = 262144, ..0 }
	if bf.open_ops(&dev, &dd, &ops) ~= bt.OK then return 10 end
	defer bf.close(&dev)
	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK or (caps.flags & bt.CAP_WAVE64) == 0 then return 11 end
	local slab: bt.Slab
	if bf.alloc_slab(&dev, 1048576, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &slab) ~= bt.OK then return 12 end
	defer bf.free_slab(&dev, &slab)
	local ib: bt.Buffer
	if bf.slice_buffer(&slab, 0, 65536, &ib) ~= bt.OK then return 13 end
	local prog: bt.Program = { kind = bt.PROG_SHADER_IR, isa_id = bt.ISA_SHADER_IR, code_ptr = verify, code_bytes = verify_len, local_x = 64, local_y = 1, local_z = 1, num_bufs = 1, ..0 }
	local cd: bt.ComputeDesc = { prog = prog, flags = 3, ..0 }
	local pipe: bt.Handle
	if bf.new_compute(&dev, &cd, &pipe) ~= bt.ERR_INVALID then return 14 end
	cd.flags = bt.COMPUTE_FLAG_WAVE64
	if bf.new_compute(&dev, &cd, &pipe) ~= bt.OK then return 15 end
	local job: bt.Dispatch = { pipeline = pipe, gx = 64, gy = 1, gz = 1, ..0 }
	job.buf_va[0] = slab.gpu_va + 65536
	local elapsed: u64
	// Replay group zero indirectly; groups 1..63 come only from the direct dispatch.
	local grid = (slab.cpu_va + 196608) as *u32
	grid[0] = 1
	grid[1] = 1
	grid[2] = 1
	local rc = launch(&dev, &ib, &job, true, &elapsed, slab.gpu_va + 196608)
	if rc ~= 0 then return rc end
	local report = arena + 262144
	mem.copy(report as *u8, (slab.cpu_va + 65536) as *const u8, 81920)

	cd.prog.code_ptr = bench
	cd.prog.code_bytes = bench_len
	local pipes: [2]bt.Handle
	for mode in 0 ..< 2 do
		cd.flags = mode as u32
		if bf.new_compute(&dev, &cd, &pipes[mode as usize]) ~= bt.OK then return 17 end
	end
	job.gx = 1024
	local times: [72]u64
	for round in 0 ..< 36 do
		for slot in 0 ..< 2 do
			local mode = ((round + slot) & 1) as usize
			job.pipeline = pipes[mode]
			job.buf_va[0] = slab.gpu_va + 262144 + (mode as u64) * 262144
			rc = launch(&dev, &ib, &job, mode == 1, &times[(round as usize) * 2 + mode], 0)
			if rc ~= 0 then return rc end
		end
	end
	mem.copy((report + 81920) as *u8, (slab.cpu_va + 262144) as *const u8, 524288)
	mem.copy((report + 81920 + 524288) as *u8, &times[0] as *const u8, 576)
	return 0
end
end
HYDRO
"${HYDRO:-./hydro}" compile -t portable --reproducible "$tmp/probe.hydro" -o "$tmp/probe.asm"
cat > "$tmp/host.asm" <<'ASM'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/os/io.asm" as io
import "std/os/time.asm" as clock
import "std/bifrost/core.asm" as bf
import "std/bifrost/drivers/amd.asm" as drv
import "probe.asm" as probe

shader compute verify, local=(64, 1, 1)
	buffer result @ 0
	let id @ v0, lane @ v1, pred @ v2, zero @ v3, val @ v4, off @ v5
	id = global_id.x
	lane = id & 63
	pred = lane & 3
	zero = 0
	if u32 pred ~= zero then
		val = id + 1000
	else
		val = id + 2000
	end
	v6 = subgroup_count(pred)
	v7 = subgroup_exclusive_count(pred)
	v8 = 63
	v8 = v8 - lane
	v9 = subgroup_shuffle(val, v8)
	v10 = subgroup_broadcast_first(val)
	v11 = 20
	off = id * v11
	store32 result[off], val
	off = off + 4
	store32 result[off], v6
	off = off + 4
	store32 result[off], v7
	off = off + 4
	store32 result[off], v9
	off = off + 4
	store32 result[off], v10
	end_shader
end

shader compute bench, local=(64, 1, 1)
	buffer result @ 0
	v0 = global_id.x
	v1 = v0 << 2
	v2 = 1664525
	v3 = v0 * v2
	v3 = v3 + 1013904223
	v4 = v3 >> 16
	v3 = v3 ^ v4
	store32 result[v1], v3
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	mov rdi, [rsp + 16]
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, rc @ abi.ret0
		addr.near @a1, text_end
		addr.near @a2, verify_ir
		movi @a3, verify_ir.SIZE
		addr.near @a4, bench_ir
		movi @a5, bench_ir.SIZE
		invoke probe.run
		if rc == 0 then
			a0 = 1
			addr.near @a1, report
			movi @a2, bss_end - report
			invoke io.write_all
			if rc <s 0 then
				rc = 28
			else
				rc = 0
			end
		end
		a0 := rc
		invoke proc.exit
	end
emit proc.text
emit io.text
emit clock.text
emit bf.text
emit drv.core
emit probe.text
align 8
verify_ir: emit verify as shader_ir
bench_ir: emit bench as shader_ir
align 4096
text_end:
report = text_end + 262144
bss_end = report + 81920 + 524288 + 576
ASM
"$sap" check --target sysv_x64 --profile fast "$tmp/host.asm" 2>&1 | sed '/^\[PROVEN/d'
"$sap" build -t sysv_x64 "$tmp/host.asm" -o "$tmp/host"
chmod +x "$tmp/host"
echo 'PASS: offline Wave64 Bifrost build and contracts'
((run)) || exit 0
nodes=("${AMDGPU_RENDER_NODE:-/dev/dri/renderD128}")
if ((all)); then nodes=(/dev/dri/renderD128 /dev/dri/renderD129); fi
python3 - "$tmp/host" "${nodes[@]}" <<'PY'
import statistics
import struct
import subprocess
import sys


def value(i):
    return i + (1000 if i % 4 else 2000)


def reference(i):
    lane = i % 64
    return value(i), 48, sum(j % 4 != 0 for j in range(lane)), value(i ^ 63), value(i - lane)


def check(node):
    p = subprocess.run([sys.argv[1], node], stdout=subprocess.PIPE)
    if p.returncode:
        reason = {10: 'open', 11: 'capability', 14: 'unknown flags', 15: 'Wave64 lowering',
                  23: 'invalid PM4', 24: 'wrong CS_W32_EN', 25: 'submit', 26: 'wait',
                  29: 'indirect dispatch', 30: 'indirect VGPR encoding'}.get(p.returncode, 'probe')
        raise ValueError(f'{reason} failed (exit {p.returncode})')
    if len(p.stdout) != 81920 + 524288 + 576:
        raise ValueError(f'unexpected readback length {len(p.stdout)}')
    fields = ('if/else', 'count', 'exclusive_count', 'shuffle', 'broadcast_first')
    failures = {}
    for i, row in enumerate(struct.iter_unpack('<5I', p.stdout[:81920])):
        for name, actual, expected in zip(fields, row, reference(i)):
            if actual != expected:
                if name not in failures:
                    print(f'{node}: {name} group {i//64} lane {i%64}: {actual} != {expected}', file=sys.stderr)
                failures[name] = failures.get(name, 0) + 1
    for i in range(65536):
        x = (i * 1664525 + 1013904223) & 0xffffffff
        expected = x ^ (x >> 16)
        for mode in range(2):
            actual, = struct.unpack_from('<I', p.stdout, 81920 + mode * 262144 + i * 4)
            if actual != expected:
                raise ValueError(f'Wave{32 << mode} benchmark [{i}] {actual} != {expected}')
    pairs = list(struct.iter_unpack('<QQ', p.stdout[-576:]))[5:]
    w32, w64 = (statistics.median(column) for column in zip(*pairs))
    ratio = statistics.median(a / b for a, b in pairs)
    print(f'{node}: 65,536 elements verified, {len(pairs)} paired rounds, median submit-to-fence '
          f'Wave32 {w32/1000:.3f} us, Wave64 {w64/1000:.3f} us, paired speedup {ratio:.3f}x', flush=True)
    if failures:
        raise ValueError(f'mismatches across 4096 lanes: {failures}')
    print(f'{node}: PASS 64 x 64 lanes, 5 bit-exact results/lane', flush=True)


failed = False
for node in sys.argv[2:]:
    try:
        check(node)
    except ValueError as error:
        print(f'{node}: FAIL {error}', file=sys.stderr)
        failed = True
sys.exit(failed)
PY
