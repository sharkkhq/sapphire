#!/usr/bin/env bash
# Offline by default. --run [--all-gpus] verifies readback and times submit through fence.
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
function formats(): i32
	local caps: bt.Caps = { kind = bt.BACKEND_AMD, flags = bt.CAP_GFX | bt.CAP_BCN | bt.CAP_ASTC, ..0 }
	for n in 0 ..< bt.FORMAT_COUNT + 1 do
		local fmt = n as u32
		local before = bf.format_usage(&caps, fmt)
		if (before & bt.USAGE_STORAGE) ~= 0 then return 1 end
		caps.flags = caps.flags | bt.CAP_STORAGE_IMAGE
		local after = bf.format_usage(&caps, fmt)
		caps.flags = caps.flags ^ bt.CAP_STORAGE_IMAGE
		if fmt == bt.FMT_RGBA8 or fmt == bt.FMT_BGRA8 or fmt == bt.FMT_RGBA16F or fmt == bt.FMT_RGBA32F or fmt == bt.FMT_R32F or fmt == bt.FMT_R32U or fmt == bt.FMT_RG16F or fmt == bt.FMT_R8 or fmt == bt.FMT_RGBA8_SNORM or fmt == bt.FMT_RGB10A2 or fmt == bt.FMT_R11G11B10F then
			before = before | bt.USAGE_STORAGE
		end
		if after ~= before then return 100 + (fmt as i32) end
	end
	return 0
end

function launch(dev: *bt.Device, ib: *bt.Buffer, job: *bt.Dispatch, elapsed: *u64): i32
	local cmd: bt.Cmd
	local fence: bt.Fence
	if bf.begin(dev, &cmd, ib) ~= bt.OK then return 20 end
	if bf.dispatch(&cmd, job) ~= bt.OK then return 21 end
	if bf.finish(&cmd) ~= bt.OK then return 22 end
	local start = clock.clock_monotonic_ns()
	if bf.submit(dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 23 end
	if bf.wait(dev, &fence, 5000000000) ~= bt.OK then return 24 end
	local stop = clock.clock_monotonic_ns()
	if start == 0 or stop <= start then return 25 end
	elapsed[0] = stop - start
	return 0
end

export function run(path: u64, arena: u64, programs: *const u64, times: *u64): i32
	if path == 0 then return formats() end
	local dev: bt.Device
	local ops: bt.DriverOps
	drv.get_ops(&ops)
	local dd: bt.DeviceDesc = { kind = bt.BACKEND_AMD, flags = bt.DEV_FLAG_VALIDATE_PM4, path_cstr = path, mem = arena, mem_bytes = 262144, ..0 }
	if bf.open_ops(&dev, &dd, &ops) ~= bt.OK then return 10 end
	defer bf.close(&dev)
	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK or (caps.flags & bt.CAP_STORAGE_IMAGE) == 0 then return 11 end
	local slab: bt.Slab
	if bf.alloc_slab(&dev, 1048576, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &slab) ~= bt.OK then return 12 end
	defer bf.free_slab(&dev, &slab)
	local ib: bt.Buffer
	local table: bt.Buffer
	if bf.slice_buffer(&slab, 0, 65536, &ib) ~= bt.OK then return 13 end
	if bf.slice_buffer(&slab, 65536, 7 * bf.binding_stride(&dev), &table) ~= bt.OK then return 14 end
	local images: [7]bt.Texture
	local bindings: [7]bt.TexBinding
	for n in 0 ..< 7 do
		local i = n as usize
		local td: bt.TextureDesc = { width = 64, height = 64, depth = 1, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD | bt.MEM_READBACK, ..0 }
		local bytes: u32 = 4
		if i == 2 or i == 3 then
			td.format = bt.FMT_RGBA32F
			bytes = 16
		elseif i == 4 then
			td.format = bt.FMT_R32U
		elseif i >= 5 then
			td.width = 256
			td.height = 256
		end
		if (bf.format_usage(&caps, td.format) & bt.USAGE_STORAGE) == 0 then return 15 end
		if bf.new_texture(&dev, &td, &images[i]) ~= bt.OK then return 16 end
		if images[i].cpu_va == 0 or images[i].pitch ~= td.width * bytes then return 17 end
		mem.zero(images[i].cpu_va as *u8, (images[i].pitch * td.height) as usize)
		bindings[i].tex = &images[i] as u64
		bindings[i].filter = bt.FILTER_NEAREST
		bindings[i].wrap = 0
	end
	if bf.write_tex_table(&dev, &table, &bindings[0], 7) ~= bt.OK then return 18 end
	local pipes: [5]bt.Handle
	for n in 0 ..< 5 do
		local i = n as usize
		local prog: bt.Program = { kind = bt.PROG_SHADER_IR, isa_id = bt.ISA_SHADER_IR, code_ptr = programs[2*i], code_bytes = programs[2*i+1], local_x = 64, local_y = 1, local_z = 1, ..0 }
		if i == 2 then prog.num_bufs = 1 end
		if i == 4 then prog.num_bufs = 2 end
		local cd: bt.ComputeDesc = { prog = prog, ..0 }
		if bf.new_compute(&dev, &cd, &pipes[i]) ~= bt.OK then return 30 + (n as i32) end
	end
	local rgba = images[0].cpu_va as *u32
	local floats = images[2].cpu_va as *u32
	local source = images[5].cpu_va as *u32
	local old = (slab.cpu_va + 262144) as *u32
	local raw = (slab.cpu_va + 524288) as *u32
	for n in 0 ..< 65536 do
		local i = n as usize
		local pixel = (n as u32) * 0x9e3779b1 + 0x12345678
		source[i] = pixel
		raw[i] = 0
		old[i] = 0xffffffff
		if i < 4096 then rgba[i] = pixel end
		if i < 16384 then floats[i] = (pixel & 0x807fffff) | 0x3f000000 end
	end
	local job: bt.Dispatch = { gx = 64, gy = 1, gz = 1, ..0 }
	job.buf_va[0] = slab.gpu_va + 262144
	job.buf_va[3] = table.gpu_va
	local elapsed: u64
	for n in 0 ..< 3 do
		job.pipeline = pipes[n as usize]
		if n == 2 then job.gx = 1024 end
		local rc = launch(&dev, &ib, &job, &elapsed)
		if rc ~= 0 then return rc end
	end
	local transformed = images[1].cpu_va as *const u32
	local copied = images[3].cpu_va as *const u32
	local counts = images[4].cpu_va as *const u32
	for n in 0 ..< 4096 do
		local i = n as usize
		local pixel = rgba[i]
		if transformed[i] ~= ((pixel >> 8) | (pixel << 24)) then return 40 end
		for c in 0 ..< 4 do
			local k = i * 4 + (c as usize)
			if copied[k] ~= floats[k] then return 41 end
		end
		if counts[i] ~= 16 then return 42 end
		local seen: u32 = 0
		for lane in 0 ..< 16 do
			local value = old[i * 16 + (lane as usize)]
			if value >= 16 then return 43 end
			seen = seen | (1 << value)
		end
		if seen ~= 65535 then return 44 end
	end
	// Same input allocation, independent destinations. Alternate order after warmup.
	job.buf_va[0] = images[5].gpu_va
	job.buf_va[1] = slab.gpu_va + 524288
	for round in 0 ..< 36 do
		for slot in 0 ..< 2 do
			local mode = ((round + slot) & 1) as usize
			job.pipeline = pipes[3 + mode]
			local rc = launch(&dev, &ib, &job, &elapsed)
			if rc ~= 0 then return rc end
			if round >= 5 then times[((round - 5) as usize) * 2 + mode] = elapsed end
		end
	end
	local dest = images[6].cpu_va as *const u32
	for n in 0 ..< 65536 do
		local i = n as usize
		if dest[i] ~= source[i] then return 45 end
		if raw[i] ~= source[i] then return 46 end
	end
	for n in 0 ..< 7 do
		if bf.free_texture(&dev, &images[n as usize]) ~= bt.OK then return 47 end
	end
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
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bf
import "std/bifrost/drivers/amd.asm" as drv
import "probe.asm" as probe
assert bt.USAGE_STORAGE == 16
assert bt.CapFlags.STORAGE_IMAGE == bt.CAP_STORAGE_IMAGE
assert bt.CAP_STORAGE_IMAGE == 1 << 29
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	mov rdi, [rsp + 16]
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, path @ abi.s0, rc @ abi.ret0
		path := a0
		addr.near @a1, text_end
		addr.near @a2, programs
		addr.near @a3, report
		invoke probe.run
		if rc == 0 then
			if path ~= 0 then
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
programs:
ASM
if ((run)); then
cat >> "$tmp/host.asm" <<'ASM'
shader compute transform, local=(64, 1, 1)
	texture src @ 0
	texture dst @ 1
	v4 = global_id.x
	v5 = v4 & 63
	v6 = v4 >> 6
	(v0, v1, v2, v3) = image2d_load(src, v5, v6)
	v4 = v0
	image2d_store(dst, v5, v6, v1)
	end_shader
end
shader compute float_copy, local=(64, 1, 1)
	texture src @ 2
	texture dst @ 3
	v4 = global_id.x
	v5 = v4 & 63
	v6 = v4 >> 6
	(v0, v1, v2, v3) = image2d_load(src, v5, v6)
	image2d_store(dst, v5, v6, v0)
	end_shader
end
shader compute increment, local=(64, 1, 1)
	texture counters @ 4
	buffer returns @ 0
	v0 = global_id.x
	v1 = v0 >> 4
	v2 = v1 & 63
	v3 = v1 >> 6
	v4 = 1
	v5 = image2d_atomic_add(counters, v2, v3, v4)
	v6 = v0 << 2
	store32 returns[v6], v5
	end_shader
end
shader compute image_copy, local=(64, 1, 1)
	texture src @ 5
	texture dst @ 6
	v4 = global_id.x
	v5 = v4 & 255
	v6 = v4 >> 8
	(v0, v1, v2, v3) = image2d_load(src, v5, v6)
	image2d_store(dst, v5, v6, v0)
	end_shader
end
shader compute raw_copy, local=(64, 1, 1)
	buffer src @ 0
	buffer dst @ 1
	v0 = global_id.x
	v1 = v0 << 2
	v2 = load32 src[v1]
	store32 dst[v1], v2
	end_shader
end
qword rgba_ir, rgba_ir.SIZE, float_ir, float_ir.SIZE, add_ir, add_ir.SIZE
qword image_ir, image_ir.SIZE, raw_ir, raw_ir.SIZE
rgba_ir: emit transform as shader_ir
float_ir: emit float_copy as shader_ir
add_ir: emit increment as shader_ir
image_ir: emit image_copy as shader_ir
raw_ir: emit raw_copy as shader_ir
ASM
fi
cat >> "$tmp/host.asm" <<'ASM'
align 4096
text_end:
report = text_end + 262144
bss_end = report + 31 * 2 * 8
ASM
"$sap" check --target sysv_x64 --profile fast "$tmp/host.asm" 2>&1 | sed '/^\[PROVEN/d'
"$sap" build -t sysv_x64 "$tmp/host.asm" -o "$tmp/host"
chmod +x "$tmp/host"
"$tmp/host"
echo 'PASS: offline AMD storage image contracts and format usage with/without capability'
((run)) || exit 0
nodes=("${AMDGPU_RENDER_NODE:-/dev/dri/renderD128}")
if ((all)); then nodes=(/dev/dri/renderD128 /dev/dri/renderD129); fi
python3 - "$tmp/host" "${nodes[@]}" <<'PY'
import statistics
import struct
import subprocess
import sys

errors = {10: 'open', 11: 'capability', 15: 'format usage', 16: 'texture', 17: 'pitch/mapping',
          18: 'descriptor table', 21: 'dispatch', 23: 'submit', 24: 'wait', 40: 'RGBA8 transform',
          41: 'RGBA32F copy', 42: 'R32U sum', 43: 'atomic return range', 44: 'atomic uniqueness',
          45: 'image benchmark readback', 46: 'buffer benchmark readback'}
failed = False
for node in sys.argv[2:]:
    p = subprocess.run([sys.argv[1], node], stdout=subprocess.PIPE)
    if p.returncode or len(p.stdout) != 31 * 16:
        reason = errors.get(p.returncode, 'probe')
        print(f'{node}: FAIL {reason} (exit {p.returncode}, {len(p.stdout)} bytes)', file=sys.stderr)
        failed = True
        continue
    pairs = list(struct.iter_unpack('<QQ', p.stdout))
    image, raw = (statistics.median(column) for column in zip(*pairs))
    speedup = statistics.median(b / a for a, b in pairs)
    print(f'{node}: PASS 4096 RGBA8, RGBA32F and R32U pixels, 65536 atomic returns; '
          f'256x256 RGBA8, 31 paired rounds, median submit-to-fence image {image/1000:.3f} us, '
          f'buffer {raw/1000:.3f} us, paired image speedup {speedup:.3f}x')
sys.exit(failed)
PY
