#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh
sap=${SAPPHIRE:-./sapphire}
hydro=${HYDRO:-./hydro}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for spec in 'fragment u32' 'compute u32' 'vertex f32' 'vertex i32' 'vertex u32x2'; do
	read -r stage type <<< "$spec"
	if [[ $stage == compute ]]; then stage='compute bad, local=(1, 1, 1)'; else stage+=" bad"; fi
	printf 'shader %s\n\tinput record: %s @ vertex_index\nend\n' "$stage" "$type" > "$tmp/bad.hydro"
	if "$hydro" check "$tmp/bad.hydro" > "$tmp/log" 2>&1; then echo "accepted $spec"; exit 1; fi
	grep -Fq 'vertex_index requires a u32 input in a vertex shader' "$tmp/log" || { cat "$tmp/log"; exit 1; }
done

cat > "$tmp/shaders.hydro" <<'EOF'
module_version 1, 0, 0

struct Link
	red: f32
	green: f32
	blue: f32
	alpha: f32
end

export shader vertex fetch
	buffer readonly aux: [f32] @ 0
	input record: u32 @ vertex_index
	input instance: u32 @ instance_id
	input pos: f32x4 @ in_pos
	output clip: f32x4 @ clip_pos
	output color: Link @ varyings
	clip = pos
	clip.x = pos.x + (instance as f32)
	color.red = aux[record]
	color.green = 1.0
	color.blue = 0.0
	color.alpha = 1.0
end

export shader vertex attribute
	input pos: f32x4 @ in_pos
	input col: f32x4 @ in_col
	input instance: u32 @ instance_id
	output clip: f32x4 @ clip_pos
	output color: Link @ varyings
	clip = pos
	clip.x = pos.x + (instance as f32)
	color.red = col.x
	color.green = 1.0
	color.blue = 0.0
	color.alpha = 1.0
end

// No vertex buffer: subtract in u32 before accessing a three-record stream.
export shader vertex precise
	buffer readonly aux: [f32] @ 0
	input record: u32 @ vertex_index
	input instance: u32 @ instance_id
	output clip: f32x4 @ clip_pos
	output color: Link @ varyings
	local idx: u32 = record - 16777216
	clip.x = aux[idx + 8] + (instance as f32)
	clip.y = aux[idx + 16]
	clip.z = 0.5
	clip.w = 1.0
	color.red = aux[idx]
	color.green = 1.0
	color.blue = 0.0
	color.alpha = 1.0
end

export shader fragment paint
	mrt 0, rgba
	input color: Link @ varyings
	output pixel: f32x4 @ mrt0
	pixel = f32x4(color.red, color.green, color.blue, color.alpha)
end

EOF

cat > "$tmp/scene.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf

export struct State
	dev: bt.Device
	cmd: bt.Cmd
	mem: [131072]u8
	expected: [4096]u32
end

region text
export function run(st: *State, shaders: *const bt.Program, ops: *const bt.DriverOps, gpu: u32): i32
	local dd: bt.DeviceDesc = {mem = (&st.mem[0]) as u64, mem_bytes = 131072, power = bt.POWER_LOW, flags = bt.DEV_FLAG_REQUIRE_GFX, ..0}
	if gpu ~= 0 then dd.flags = dd.flags | bt.DEV_FLAG_VALIDATE_PM4 end
	if bf.open_ops(&st.dev, &dd, ops) ~= bt.OK then return 1 end
	local slab: bt.Slab
	local commands: bt.Slab
	local stream: bt.Buffer
	if bf.alloc_slab(&st.dev, 65536, bt.MEM_UPLOAD, &slab) ~= bt.OK then return 2 end
	if bf.alloc_slab(&st.dev, 65536, bt.MEM_UPLOAD, &commands) ~= bt.OK then return 3 end
	if bf.slice_buffer(&commands, 0, 65536, &stream) ~= bt.OK then return 4 end
	local target: bt.Texture
	local td: bt.TextureDesc = {width = 64, height = 64, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0}
	if bf.new_texture(&st.dev, &td, &target) ~= bt.OK then return 5 end
	local pass: bt.Pass = {color_count = 1, vp = {x = 0, y = 0, w = 64, h = 64}, ..0}
	pass.color[0] = {tex = target.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, ..0}
	local vb = slab.cpu_va as *f32
	local aux = (slab.cpu_va + 512) as *f32
	local indices = (slab.cpu_va + 1024) as *u32
	indices[0] = 3; indices[1] = 3
	indices[2] = 2; indices[3] = 0; indices[4] = 2; indices[5] = 1
	aux[0] = 0.125; aux[1] = 0.375; aux[2] = 0.625; aux[3] = 0.875
	aux[8] = -0.875; aux[9] = -0.125; aux[10] = -0.5; aux[11] = -0.875
	aux[16] = -0.75; aux[17] = -0.75; aux[18] = 0.75; aux[19] = 0.75
	local i: u32 = 0
	while i < 4 do
		vb[i*8] = aux[i+8]; vb[i*8+1] = aux[i+16]
		vb[i*8+2] = 0.5; vb[i*8+3] = 1.0; vb[i*8+4] = aux[i]
		i += 1
	end
	local mode: u32 = 0
	while mode < 3 do
		local gd: bt.GfxDesc = {fs = shaders[0], color_count = 1, cull = bt.CULL_NONE, blend = bt.BLEND_OPAQUE, vb_stride = 32, ..0}
		gd.color_fmt[0] = bt.FMT_BGRA8
		local draw: bt.Draw = {vb_va = slab.gpu_va, vb_stride = 32, instances = 2, ..0}
		if mode == 0 then
			// Two lines share record 2; both must match, in both instances.
			gd.topology = 2
			draw.ib_va = slab.gpu_va + 1024; draw.idx_type = bt.IDX_U32
			draw.first_index = 2; draw.first_vertex = 1; draw.count = 4
		elseif mode == 1 then
			draw.count = 3; draw.first_vertex = 1
		else
			draw.ib_va = slab.gpu_va + 1024; draw.idx_type = bt.IDX_U32
			draw.first_index = 3; draw.count = 3; draw.vertex_offset = 1
		end
		// Expand the reference independently so an ignored base or prefix cannot pass both paths.
		local expanded = (slab.cpu_va + 2048) as *f32
		i = 0
		while i < draw.count do
			local record = i + 1
			if mode == 0 then record = indices[i+2] end
			if mode == 2 then record = indices[i+3] + 1 end
			local component: u32 = 0
			while component < 5 do
				expanded[i*8+component] = vb[record*8+component]
				component += 1
			end
			i += 1
		end
		local variant: u32 = 1
		while variant <= 3 do
			if variant == 3 then
				if gpu ~= 0 or mode ~= 1 then break end
				draw.vb_va = 0; draw.first_vertex = 16777217
			end
			gd.vs = shaders[variant]
			if bf.new_gfx(&st.dev, &gd, &draw.pipeline) ~= bt.OK then return 6 end
			if bf.begin(&st.dev, &st.cmd, &stream) ~= bt.OK then return 7 end
			if bf.begin_pass(&st.cmd, &pass) ~= bt.OK then return 8 end
			if bf.constants(&st.cmd, bt.STAGE_VS_BUF, (slab.gpu_va + 512) as *const u8, 128) ~= bt.OK then return 9 end
			if variant == 1 then
				local reference: bt.Draw = {pipeline = draw.pipeline, vb_va = slab.gpu_va + 2048, vb_stride = 32, count = draw.count, instances = 2, ..0}
				if bf.draw(&st.cmd, &reference) ~= bt.OK then return 10 end
			elseif bf.draw(&st.cmd, &draw) ~= bt.OK then return 10 end
			if bf.end_pass(&st.cmd) ~= bt.OK then return 11 end
			if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 12 end
			if bf.finish(&st.cmd) ~= bt.OK then return 13 end
			local fence: bt.Fence
			if bf.submit(&st.dev, bt.QUEUE_GFX, &st.cmd, &fence) ~= bt.OK then return 14 end
			if bf.wait(&st.dev, &fence, 0xffffffffffffffff) ~= bt.OK then return 15 end
			local seen: u32 = 0
			i = 0
			while i < 4096 do
				local row = (target.cpu_va + ((i >> 6) as u64) * (target.pitch as u64)) as *const u32
				local pixel = row[i & 63]
				if variant == 1 then st.expected[i] = pixel
				elseif st.expected[i] ~= pixel then return 20 + (mode as i32) * 4 + (variant as i32) end
				if (pixel & 0xff00) ~= 0 then seen = seen | (1 << ((i >> 4) & 3)) end
				i += 1
			end
			if seen ~= 15 then return 40 + (mode as i32) end
			variant += 1
		end
		mode += 1
	end
	return bf.close(&st.dev)
end
end
EOF
"$hydro" compile "$tmp/shaders.hydro" -o "$tmp/shaders.asm"
for tgt in shader_ir spirv10 apple_msl amd_rdna2 amd_rdna3 adreno_a7xx nvidia_sm80 dxil intel_gen9 intel_gen12 intel_xe intel_xe2 nvidia_sm30 nvidia_sm35 nvidia_sm50; do
	printf 'import "%s/shaders.asm" as shaders\nemit shaders.fetch as %s\n' "$tmp" "$tgt" > "$tmp/lower.asm"
	case $tgt in
		dxil|intel_*|nvidia_sm30|nvidia_sm35|nvidia_sm50)
			if "$sap" build --target sysv_x64 "$tmp/lower.asm" -o "$tmp/$tgt" > "$tmp/log" 2>&1; then echo "unexpected support: $tgt"; exit 1; fi
			grep -q 'unsupported by selected target' "$tmp/log" || { cat "$tmp/log"; exit 1; } ;;
		*) "$sap" build --target sysv_x64 "$tmp/lower.asm" -o "$tmp/$tgt"; test -s "$tmp/$tgt" ;;
	esac
done
if command -v spirv-val >/dev/null; then spirv-val "$tmp/spirv10"; fi
if command -v spirv-dis >/dev/null; then
	spirv-dis "$tmp/spirv10" -o "$tmp/vs.spvasm"
	grep -q 'BuiltIn VertexIndex' "$tmp/vs.spvasm"
	grep -q 'BuiltIn InstanceIndex' "$tmp/vs.spvasm"
fi
grep -q '=vid;' "$tmp/apple_msl"

run_scene() {
	local tgt=$1 isa=$2 driver=cpu abi=sysv_x64 runner=run_x64 kind=NATIVE gpu=0
	case $tgt in
		amd_rdna2) driver=amd; gpu=1 ;;
		cpu_a64_neon) abi=aapcs64; runner=run_a64 ;;
		shader_ir) kind=SHADER_IR ;;
	esac
	cat > "$tmp/host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/bifrost/types.asm" as bt
import "std/bifrost/auto.asm" as auto
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/drivers/$driver.asm" as driver
import "$tmp/scene.hydro" as scene
import "$tmp/shaders.hydro" as shaders
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		addr.near @a0, ops
		invoke driver.get_ops
		addr.near @a0, storage
		addr.near @a1, programs
		addr.near @a2, ops
		a3 = $gpu
		invoke scene.run
		a0 := result
		invoke proc.exit
	end
emit proc.text
emit auto.core
emit bf.swapchain
emit scene.text
EOF
	for sh in paint attribute fetch precise; do
		printf 'align 32\ncode_%s: emit shaders.%s as %s\n' "$sh" "$sh" "$tgt" >> "$tmp/host.asm"
	done
	echo 'align 8
programs:' >> "$tmp/host.asm"
	for sh in code_paint code_attribute code_fetch code_precise; do
		cat >> "$tmp/host.asm" <<EOF
	dword bt.PROG_$kind, bt.ISA_$isa
	qword $sh, $sh.SIZE
	dword $sh.INSTRLEN, $sh.FULLREGS, $sh.CONSTVEC4S, 0, 0, 0, 0, 0, 0, $sh.NUM_BUFS
EOF
	done
	cat >> "$tmp/host.asm" <<'EOF'
assert $ - programs == 4 * bt.Program.SIZE
text_end:
align 4096
region bss, nobits
	ops: reserve bt.DriverOps
	align 64
	storage: reserve scene.State
end
emit bss
bss_end:
EOF
	"$sap" build --target "$abi" "$tmp/host.asm" -o "$tmp/test"
	chmod +x "$tmp/test"
	"$runner" "$tmp/test" || { echo "FAIL: $tgt status $?"; exit 1; }
	echo "PASS: $tgt vertex_index vs explicit attribute"
}
run_scene shader_ir SHADER_IR
run_scene cpu_x64_sse2 CPU_SSE2
if grep -qw avx2 /proc/cpuinfo; then run_scene cpu_x64_avx2 CPU_AVX2; fi
if [[ $HOST_ARCH == aarch64 || -n $A64_QEMU ]]; then run_scene cpu_a64_neon CPU_NEON; fi
if [[ $HOST_ARCH == x86_64 ]] && grep -qs '^0x1002$' /sys/class/drm/renderD*/device/vendor; then run_scene amd_rdna2 AMD_RDNA2; fi
