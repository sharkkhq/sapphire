#!/usr/bin/env bash
# Offline contracts/build by default; --run [--all-gpus] checks pixels and times paired draws.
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
abis=sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64
for file in std/bifrost/types.asm std/bifrost/drivers/{textures,amd}.asm std/gpu/amd/pm4_verify.hydro; do
	"$sap" check --target "$abis" --check-unemitted --std-pin --pin-safe "$file" 2>&1 | sed '/^# target:/d; /^# check summary:/d'
done
cat > "$tmp/probe.hydro" <<'HYDRO'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bf
import "std/bifrost/drivers/amd.asm" as drv
import "std/os/time.asm" as clock
import "std/gpu/amd/pm4_verify.hydro" as pm4

region text
function quad(data: *f32, left: f32, right: f32, reverse: bool)
	for n in 0 ..< 6 do
		local i = (n as usize) * 8
		local x = left
		if n == 1 or n == 2 or n == 4 then x = right end
		if reverse then x = left + right - x end
		data[i] = x
		data[i+1] = -1.0
		if n == 2 or n >= 4 then data[i+1] = 1.0 end
		data[i+2] = 0.5
		data[i+3] = 1.0
	end
end

function render(dev: *bt.Device, ib: *bt.Buffer, pass: *bt.Pass, draws: *bt.Draw, count: usize, elapsed: *u64): i32
	local cmd: bt.Cmd
	local fence: bt.Fence
	if bf.begin(dev, &cmd, ib) ~= bt.OK then return 20 end
	if bf.begin_pass(&cmd, pass) ~= bt.OK then return 21 end
	for i in 0 ..< count do
		if bf.draw(&cmd, &draws[i as usize]) ~= bt.OK then return 22 + (i as i32) end
	end
	if bf.end_pass(&cmd) ~= bt.OK then return 25 end
	if bf.finish(&cmd) ~= bt.OK then return 26 end
	local start = clock.clock_monotonic_ns()
	if bf.submit(dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 27 end
	if bf.wait(dev, &fence, 5000000000) ~= bt.OK then return 28 end
	local stop = clock.clock_monotonic_ns()
	if start == 0 or stop <= start then return 29 end
	elapsed[0] = stop - start
	return 0
end

function check_pixels(tex: *bt.Texture, left: u32, right: u32): i32
	for y in 0 ..< tex.height do
		local row = (tex.cpu_va + (y as u64) * (tex.pitch as u64)) as *const u32
		for x in 0 ..< tex.width do
			if (x as u32) < tex.width / 2 then
				if row[x as usize] ~= left then return 1 end
			elseif row[x as usize] ~= right then return 2 end
		end
	end
	return 0
end

export function run(path: u64, arena: u64, programs: *const u64, times: *u64): i32
	local caps: bt.Caps = { kind = bt.BACKEND_AMD, flags = bt.CAP_GFX, ..0 }
	if bf.format_usage(&caps, bt.FMT_D32F_S8) ~= 0 then return 1 end
	caps.flags = caps.flags | bt.CAP_STENCIL
	if bf.format_usage(&caps, bt.FMT_D32F_S8) ~= (bt.USAGE_DEPTH | bt.USAGE_STENCIL) then return 2 end
	local pitch, bytes = pm4.surface_layout(1, pm4.SW_64KB_Z, 257, 129)
	if pitch ~= 512 or bytes ~= 131072 then return 3 end
	if path == 0 then return 0 end
	local dev: bt.Device
	local ops: bt.DriverOps
	drv.get_ops(&ops)
	local dd: bt.DeviceDesc = { kind = bt.BACKEND_AMD, flags = bt.DEV_FLAG_VALIDATE_PM4, path_cstr = path, mem = arena, mem_bytes = 262144, ..0 }
	if bf.open_ops(&dev, &dd, &ops) ~= bt.OK then return 10 end
	defer bf.close(&dev)
	if bf.caps(&dev, &caps) ~= bt.OK or (caps.flags & bt.CAP_STENCIL) == 0 then return 11 end
	local slab: bt.Slab
	if bf.alloc_slab(&dev, 131072, bt.MEM_UPLOAD | bt.MEM_CMD, &slab) ~= bt.OK then return 12 end
	defer bf.free_slab(&dev, &slab)
	local ib: bt.Buffer
	if bf.slice_buffer(&slab, 0, 65536, &ib) ~= bt.OK then return 13 end
	local vertices = (slab.cpu_va + 65536) as *f32
	quad(vertices, -1.0, 1.0, false)
	quad(&vertices[48], -1.0, 0.0, false)
	quad(&vertices[96], 0.0, 1.0, true)
	local draws: [8]bt.Draw
	for n in 0 ..< 8 do
		local i = n as usize
		local vs: bt.Program = { kind = bt.PROG_SHADER_IR, isa_id = bt.ISA_SHADER_IR, code_ptr = programs[0], code_bytes = programs[1], num_bufs = bt.STAGE_VERTEX << 8, local_x = 1, local_y = 1, local_z = 1, ..0 }
		local fragment = vs
		fragment.num_bufs = bt.STAGE_FRAGMENT << 8
		fragment.code_ptr = programs[2]
		fragment.code_bytes = programs[3]
		if i == 2 or i == 7 then
			fragment.code_ptr = programs[4]
			fragment.code_bytes = programs[5]
		end
		local gd: bt.GfxDesc = { vs = vs, fs = fragment, color_count = 1, depth_fmt = bt.FMT_D32F_S8, topology = bt.GFX_FLAG_STENCIL, depth_cmp = bt.Compare.ALWAYS, depth_write = bt.DEPTH_WRITE_OFF, vb_stride = 32, ..0 }
		gd.color_fmt[0] = bt.FMT_RGBA8
		local face: bt.StencilFace = { cmp = bt.Compare.EQUAL, ref = 0x5a, read_mask = 255, ..0 }
		local sd: bt.GfxStencilDesc = { base = gd, front = face, stencil_flags = bt.STENCIL_ENABLE, ..0 }
		local draw: bt.Draw = { vb_va = slab.gpu_va + 65536, count = 6, instances = 1, vb_stride = 32, ..0 }
		if i == 0 or i == 3 or i == 5 then
			sd.base.flags = bt.GFX_FLAG_NO_COLOR
			sd.front.cmp = bt.Compare.ALWAYS
			sd.front.write_mask = 255
			sd.front.zpass_op = bt.StencilOp.REPLACE
			draw.vb_va = draw.vb_va + 192
			if i == 3 then sd.front.zpass_op = bt.StencilOp.INCR_CLAMP end
			if i == 5 then
				sd.stencil_flags = bt.STENCIL_ENABLE | bt.STENCIL_TWO_SIDED
				sd.back = sd.front
				sd.back.zpass_op = bt.StencilOp.INCR_CLAMP
				draw.count = 12
			end
		elseif i == 2 then sd.front.cmp = bt.STENCIL_NOTEQUAL
		elseif i == 4 or i == 7 then sd.front.ref = 2
		elseif i == 6 then sd.base.topology = 0 end
		if i == 0 then
			sd.front.fail_op = 255
			if bf.new_gfx(&dev, &sd.base, &draw.pipeline) ~= bt.ERR_INVALID then return 18 end
			sd.front.fail_op = bt.StencilOp.KEEP
		end
		if bf.new_gfx(&dev, &sd.base, &draw.pipeline) ~= bt.OK then return 30 + (n as i32) end
		draws[i] = draw
	end
	local elapsed: u64
	local batch: [3]bt.Draw
	for size in 0 ..< 2 do
		local td: bt.TextureDesc = { width = 64, height = 64, depth = 1, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD | bt.MEM_READBACK, ..0 }
		if size == 1 then
			td.width = 256
			td.height = 256
		end
		local color: bt.Texture
		local depth: bt.Texture
		if bf.new_texture(&dev, &td, &color) ~= bt.OK or color.cpu_va == 0 then return 14 end
		td.format = bt.FMT_D32F_S8
		if bf.new_texture(&dev, &td, &depth) ~= bt.OK then return 15 end
		if (depth.gpu_va & 65535) ~= 0 then return 16 end
		local pass: bt.Pass = { color_count = 1, depth_tex = depth.handle, depth_load = bt.LOAD_CLEAR, clear_depth = 1.0, flags = bt.PASS_FLAG_CLEAR_STENCIL, ..0 }
		pass.color[0].tex = color.handle
		pass.color[0].load = bt.LOAD_CLEAR
		local rc = render(&dev, &ib, &pass, &draws[0], 3, &elapsed)
		if rc ~= 0 then return rc end
		rc = check_pixels(&color, 0xff0000ff, 0xffff0000)
		if rc ~= 0 then return 40 + rc end
		pass.depth_load = bt.LOAD_KEEP
		if size == 0 then
			batch[0] = draws[3]
			batch[1] = draws[3]
			batch[1].vb_va = draws[1].vb_va
			batch[2] = draws[4]
			rc = render(&dev, &ib, &pass, &batch[0], 3, &elapsed)
			if rc ~= 0 then return rc end
			rc = check_pixels(&color, 0xff0000ff, 0)
			if rc ~= 0 then return 50 + rc end
			pass.flags = bt.PASS_FLAG_CLEAR_STENCIL | (1 << bt.PASS_CLEAR_STENCIL_SHIFT)
			batch[0] = draws[5]
			batch[1] = draws[1]
			batch[2] = draws[7]
			rc = render(&dev, &ib, &pass, &batch[0], 3, &elapsed)
			if rc ~= 0 then return rc end
			rc = check_pixels(&color, 0xff0000ff, 0xffff0000)
			if rc ~= 0 then return 60 + rc end
			// Rebind without stencil in the same pass. Both halves must turn red.
			pass.flags = 0
			batch[0] = draws[2]
			batch[1] = draws[6]
			rc = render(&dev, &ib, &pass, &batch[0], 2, &elapsed)
			if rc ~= 0 then return rc end
			rc = check_pixels(&color, 0xff0000ff, 0xff0000ff)
			if rc ~= 0 then return 64 + rc end
		else
			pass.flags = 0
			for round in 0 ..< 36 do
				for slot in 0 ..< 2 do
					local mode = ((round + slot) & 1) as usize
					local index: usize = 1
					if mode == 1 then index = 6 end
					rc = render(&dev, &ib, &pass, &draws[index], 1, &elapsed)
					if rc ~= 0 then return rc end
					if round >= 5 then times[((round - 5) as usize) * 2 + mode] = elapsed end
					if round == 35 then
						local right: u32 = 0
						if mode == 1 then right = 0xff0000ff end
						rc = check_pixels(&color, 0xff0000ff, right)
						if rc ~= 0 then return 70 + rc end
					end
				end
			end
		end
		if bf.free_texture(&dev, &color) ~= bt.OK or bf.free_texture(&dev, &depth) ~= bt.OK then return 17 end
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
import "std/bifrost/core.asm" as bf
import "std/bifrost/drivers/amd.asm" as drv
import "probe.asm" as probe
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
shader fragment red
	mrt 0, rgba
	v0 = 1.0
	v1 = 0.0
	v2 = 0.0
	v3 = 1.0
	end_shader
end
shader fragment blue
	mrt 0, rgba
	v0 = 0.0
	v1 = 0.0
	v2 = 1.0
	v3 = 1.0
	end_shader
end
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
					rc = 80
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
qword vs_ir, vs_ir.SIZE, red_ir, red_ir.SIZE, blue_ir, blue_ir.SIZE
vs_ir: emit position as shader_ir
red_ir: emit red as shader_ir
blue_ir: emit blue as shader_ir
align 4096
text_end:
report = text_end + 262144
bss_end = report + 31 * 2 * 8
ASM
"$sap" check --target sysv_x64 --profile fast "$tmp/host.asm" 2>&1 | sed '/^\[PROVEN/d'
"$sap" build -t sysv_x64 "$tmp/host.asm" -o "$tmp/host"
chmod +x "$tmp/host"
"$tmp/host"
echo 'PASS: six-ABI contracts, offline build, stencil format usage and S8 tile bounds'
((run)) || exit 0
nodes=("${AMDGPU_RENDER_NODE:-/dev/dri/renderD128}")
if ((all)); then nodes=(/dev/dri/renderD128 /dev/dri/renderD129); fi
python3 - "$tmp/host" "${nodes[@]}" <<'PY'
import statistics
import struct
import subprocess
import sys

failed = False
for node in sys.argv[2:]:
    p = subprocess.run([sys.argv[1], node], stdout=subprocess.PIPE)
    if p.returncode or len(p.stdout) != 31 * 16:
        stages = {10: 'open', 11: 'capability', 15: 'D32F_S8 allocation', 18: 'invalid op',
                  21: 'begin pass', 27: 'submit', 28: 'wait', 41: 'mask', 51: 'increment',
                  61: 'two-sided', 65: 'disable', 71: 'benchmark'}
        stage = stages.get(p.returncode, stages.get(p.returncode - 1, 'probe'))
        print(f'{node}: FAIL {stage} exit {p.returncode}, {len(p.stdout)} bytes', file=sys.stderr)
        failed = True
        continue
    pairs = list(struct.iter_unpack('<QQ', p.stdout))
    masked, plain = (statistics.median(column) for column in zip(*pairs))
    ratio = statistics.median(a / b for a, b in pairs)
    print(f'{node}: PASS 64x64 replace/equal/not-equal, increment, two-sided; '
          f'256x256 31 paired rounds, median submit-to-fence masked {masked/1000:.3f} us, '
          f'unmasked {plain/1000:.3f} us, median paired ratio {ratio:.3f}x')
sys.exit(failed)
PY
