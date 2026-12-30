#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bifrost_texture_slots.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/slots.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.hydro" as sc
import "std/gpu/shader_ir.hydro" as ir
export struct Programs
	vs: bt.Program
	f15: bt.Program
	f16: bt.Program
	layer: bt.Program
	f255: bt.Program
end
struct Vert
	x: f32
	y: f32
	u: f32
	v: f32
end
region text
function quad(v: *Vert, x: f32, y: f32)
	v[0] = { x = x, y = y, u = 0.5, v = 0.5 }
	v[1] = { x = x + 0.5, y = y, u = 0.5, v = 0.5 }
	v[2] = { x = x + 0.5, y = y - 2.0, u = 0.5, v = 0.5 }
	v[3] = v[0]; v[4] = v[2]
	v[5] = { x = x, y = y - 2.0, u = 0.5, v = 0.5 }
end
export function run(p: *const Programs, arena: u64): i32
	local dev: bt.Device
	local dd: bt.DeviceDesc = { kind = bt.BACKEND_CPU, flags = bt.DEV_FLAG_REQUIRE_GFX, mem = arena, mem_bytes = 65536, ..0 }
	if bfa.open(&dev, &dd) ~= bt.OK then return 1 end
	local lim: sc.TextureSlotLimit
	if sc.texture_slot_limit(&dev, ir.SH_STAGE_FRAGMENT, ir.SH_OP_SAMPLE_TEX2D) ~= 256 then return 2 end
	if sc.texture_slot_check(&dev, ir.SH_STAGE_FRAGMENT, ir.SH_OP_SAMPLE_TEX2D, 255, &lim) ~= bt.OK or lim.slot ~= 255 or lim.limit ~= 256 or lim.stage ~= 2 or lim.backend ~= bt.BACKEND_CPU then return 3 end
	if sc.texture_slot_check(&dev, ir.SH_STAGE_FRAGMENT, ir.SH_OP_SAMPLE_TEX2D, 256, &lim) ~= bt.ERR_UNSUPPORTED or lim.slot ~= 256 or lim.limit ~= 256 or lim.stage ~= 2 or lim.backend ~= bt.BACKEND_CPU then return 4 end
	if sc.texture_slot_limit(&dev, ir.SH_STAGE_FRAGMENT, ir.SH_OP_GATHER_TEX2D) ~= 0 then return 5 end
	if sc.texture_slot_limit(&dev, ir.SH_STAGE_COMPUTE, ir.SH_OP_SAMPLE_TEX2D) ~= 0 then return 5 end
	if sc.texture_slot_check(&dev, ir.SH_STAGE_FRAGMENT, ir.SH_OP_SAMPLE_TEX2D, 255, nil) ~= bt.OK then return 5 end
	if sc.texture_slots_check(&dev, ir.SH_STAGE_FRAGMENT, &p.vs, nil) ~= bt.OK then return 5 end
	local builder: ir.ShaderIr
	local ops: [4]ir.ShaderIrOp
	if not ir.init(&builder, &ops[0], 4, 1, 1, 1) or not ir.sample_tex2d(&builder, 0, 4, 5, 255) or ir.sample_tex2d(&builder, 0, 4, 5, 256) or not ir.gather_tex2d(&builder, 0, 4, 5, 15, 3) or ir.gather_tex2d(&builder, 0, 4, 5, 16, 0) then return 28 end
	local amd: bt.Device = { kind = bt.BACKEND_AMD, ..0 }
	local adreno: bt.Device = { kind = bt.BACKEND_ADRENO, ..0 }
	local metal: bt.Device = { kind = bt.BACKEND_METAL, ..0 }
	if sc.texture_slot_check(&adreno, ir.SH_STAGE_FRAGMENT, ir.SH_OP_SAMPLE_TEX2D, 16, &lim) ~= bt.ERR_UNSUPPORTED or lim.slot ~= 16 or lim.limit ~= 16 or lim.stage ~= 2 or lim.backend ~= bt.BACKEND_ADRENO or lim.op ~= ir.SH_OP_SAMPLE_TEX2D then return 37 end
	if sc.texture_slot_check(&metal, ir.SH_STAGE_VERTEX, ir.SH_OP_SAMPLE_TEX2D, 16, &lim) ~= bt.ERR_UNSUPPORTED or lim.slot ~= 16 or lim.limit ~= 16 or lim.stage ~= 1 or lim.backend ~= bt.BACKEND_METAL or lim.op ~= ir.SH_OP_SAMPLE_TEX2D then return 38 end
	if sc.texture_slot_check(&amd, ir.SH_STAGE_VERTEX, ir.SH_OP_SAMPLE_TEX2D, 16, &lim) ~= bt.ERR_UNSUPPORTED or lim.slot ~= 16 or lim.limit ~= 16 or lim.stage ~= 1 or lim.backend ~= bt.BACKEND_AMD then return 6 end
	local raw: ir.ShaderIrOp = { op = ir.SH_OP_SAMPLE_TEX2D as u8, imm32 = 16, ..0 }
	local prog: bt.Program = { kind = bt.ProgramKind.SHADER_IR, code_ptr = (&raw) as u64, code_bytes = 8, ..0 }
	if sc.texture_slots_check(&amd, ir.SH_STAGE_FRAGMENT, &prog, &lim) ~= bt.ERR_UNSUPPORTED or lim.slot ~= 16 or lim.limit ~= 16 then return 7 end
	if sc.texture_slots_check(&dev, ir.SH_STAGE_FRAGMENT, &prog, &lim) ~= bt.OK or lim.slot ~= 16 or lim.limit ~= 256 then return 8 end
	local cache: sc.PsoCache
	local entries: [1]sc.PsoEntry
	if sc.pso_cache_init(&cache, &dev, nil, &entries[0], 1) ~= bt.OK then return 34 end
	local badop: ir.ShaderIrOp = { op = ir.SH_OP_SAMPLE_TEX2D as u8, imm32 = 256, ..0 }
	local badprog: bt.Program = { kind = bt.ProgramKind.SHADER_IR, code_ptr = (&badop) as u64, code_bytes = 8, ..0 }
	local pair: sc.ShaderPair = { vertex = p.vs, fragment = badprog }
	local key: sc.PsoKeyDesc = { programs = &pair, ..0 }
	local pipe: bt.Handle
	if sc.pso_cache_get_or_create(&cache, &key, &pipe) ~= bt.ERR_UNSUPPORTED then return 35 end
	if cache.slot_info.slot ~= 256 or cache.slot_info.limit ~= 256 or cache.slot_info.stage ~= 2 or cache.slot_info.backend ~= bt.BACKEND_CPU or cache.slot_info.op ~= ir.SH_OP_SAMPLE_TEX2D then return 36 end
	local texs: [18]bt.Texture
	local views: [256]sc.Texture2D
	for i in 0 ..< 256 do views[i] = { ..0 } end
	local td: bt.TextureDesc = { width = 1, height = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD | bt.MEM_GPU, mip_levels = 1, ..0 }
	for i in 0 ..< 18 do
		if bf.new_texture(&dev, &td, &texs[i]) ~= bt.OK then return 9 end
		local pixel = texs[i].cpu_va as *u32
		pixel.* = 0xFF000000 | ((i as u32) + 1)
		if i == 17 then pixel.* = 0xFF0000A5 end
		local slot = i
		if i == 17 then slot = 255 end
		sc.texture2d_init(&texs[i], &views[slot])
		views[slot].min_filter = sc.NEAREST_FILTER
		views[slot].mag_filter = sc.NEAREST_FILTER
	end
	local tbl: bt.Slab
	local vb: bt.Slab
	local ib: bt.Slab
	if bf.alloc_slab(&dev, 32768, bt.MEM_UPLOAD | bt.MEM_GPU, &tbl) ~= bt.OK then return 10 end
	if bf.alloc_slab(&dev, 4096, bt.MEM_UPLOAD | bt.MEM_GPU, &vb) ~= bt.OK then return 11 end
	if bf.alloc_slab(&dev, 262144, bt.MEM_UPLOAD | bt.MEM_GPU, &ib) ~= bt.OK then return 12 end
	local table: bt.Buffer; local verts: bt.Buffer; local commands: bt.Buffer
	bf.slice_buffer(&tbl, 0, 12288, &table); bf.slice_buffer(&vb, 0, 4096, &verts); bf.slice_buffer(&ib, 0, 262144, &commands)
	if sc.texture2d_bind_table(&dev, &table, &views[0], 17) ~= bt.OK then return 13 end
	local sparse: bt.Buffer
	bf.slice_buffer(&tbl, 12288, 12288, &sparse)
	for i in 5 ..< 16 do views[i] = { ..0 } end
	if sc.texture2d_bind_table(&dev, &sparse, &views[0], 256) ~= bt.OK then return 13 end
	local v = verts.cpu_va as *Vert
	quad(&v[0], -1.0, 1.0); quad(&v[6], -0.5, 1.0); quad(&v[12], 0.0, 1.0); quad(&v[18], 0.5, 1.0)
	local rt: bt.Texture
	local rtd: bt.TextureDesc = { width = 64, height = 16, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, mip_levels = 1, ..0 }
	if bf.new_texture(&dev, &rtd, &rt) ~= bt.OK then return 14 end
	local pipes: [4]bt.Handle
	local fs: [4]bt.Program
	fs[0] = p.f15; fs[1] = p.f16; fs[2] = p.layer; fs[3] = p.f255
	for i in 0 ..< 4 do
		local gd: bt.GfxDesc = { vs = p.vs, fs = fs[i], color_count = 1, cull = bt.CULL_NONE, vb_stride = 16, ..0 }
		gd.color_fmt[0] = bt.FMT_BGRA8
		if bf.new_gfx(&dev, &gd, &pipes[i]) ~= bt.OK then return 15 end
	end
	local cmd: bt.Cmd
	local pass: bt.Pass = { color_count = 1, ..0 }
	pass.color[0].tex = rt.handle; pass.color[0].load = bt.LOAD_CLEAR; pass.color[0].clear_a = 1.0
	if bf.begin(&dev, &cmd, &commands) ~= bt.OK then return 16 end
	if bf.begin_pass(&cmd, &pass) ~= bt.OK then return 17 end
	local vp: bt.Viewport = { x = 0, y = 0, w = 64, h = 16 }
	if bf.viewport(&cmd, &vp) ~= bt.OK then return 18 end
	for i in 0 ..< 4 do
		local table_va = table.gpu_va
		if i >= 2 then table_va = sparse.gpu_va end
		local draw: bt.Draw = { pipeline = pipes[i], vb_va = verts.gpu_va + (i as u64) * 96, vb_stride = 16, count = 6, instances = 1, tex_table_va = table_va, ..0 }
		if bf.draw(&cmd, &draw) ~= bt.OK then return 19 end
	end
	if bf.end_pass(&cmd) ~= bt.OK or bf.barrier(&cmd, bt.BARRIER_TO_HOST) ~= bt.OK or bf.finish(&cmd) ~= bt.OK then return 20 end
	local fence: bt.Fence
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK or bf.wait(&dev, &fence, 0xffffffffffffffff) ~= bt.OK then return 21 end
	local row = rt.cpu_va as *const u32
	if row[6] ~= 0xFF100000 then return 30 end
	if row[18] ~= 0xFF110000 then return 31 end
	if row[38] ~= 0xFF0F1100 then return 32 end
	if row[54] ~= 0xFFA50000 then return 33 end
	for i in 0 ..< 4 do
		if bf.free_pipeline(&dev, (pipes[i].id as u64) | ((pipes[i].gen as u64) << 32)) ~= bt.OK then return 23 end
	end
	for i in 0 ..< 18 do if bf.free_texture(&dev, &texs[i]) ~= bt.OK then return 24 end end
	if bf.free_texture(&dev, &rt) ~= bt.OK then return 25 end
	if bf.free_slab(&dev, &tbl) ~= bt.OK or bf.free_slab(&dev, &vb) ~= bt.OK or bf.free_slab(&dev, &ib) ~= bt.OK then return 26 end
	if dev.res_alive ~= 0 then return 27 end
	bf.close(&dev)
	return 0
end
end
EOF
cat > "$TMP/main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/mem.hydro" as mem
import "std/bifrost/types.asm" as bt
import "std/bifrost/auto.asm" as auto
import "std/bifrost/scene.hydro" as sc
import "$TMP/slots.hydro" as rt
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
shader vertex vs
	v8 = in_pos.z
	v9 = in_pos.w
	v4 = in_pos.x
	v5 = in_pos.y
	v6 = 0
	v7 = 1065353216
	end_shader
end
shader fragment f15
	texture prior @ 15
	v4 = 1056964608
	v5 = 1056964608
	(v0, v1, v2, v3) = sample2d(prior, v4, v5)
	end_shader
end
shader fragment f16
	texture shadow @ 16
	v10 = 3202353480
	v4 = 1056964608
	v5 = 1056964608
	(v0, v1, v2, v3) = sample2d(shadow, v4, v5)
	end_shader
end
shader fragment f255
	texture high @ 255
	v4 = 1056964608
	v5 = 1056964608
	(v0, v1, v2, v3) = sample2d(high, v4, v5)
	end_shader
end
shader fragment layer
	texture albedo @ 0
	texture rough @ 1
	texture normal @ 2
	texture emissive @ 3
	texture detail @ 4
	texture shadow @ 16
	v8 = 1056964608
	v9 = 1056964608
	(v0, v1, v2, v3) = sample2d(albedo, v8, v9)
	(v4, v5, v6, v7) = sample2d(rough, v8, v9)
	v0 = fadd(v0, v4)
	(v4, v5, v6, v7) = sample2d(normal, v8, v9)
	v0 = fadd(v0, v4)
	(v4, v5, v6, v7) = sample2d(emissive, v8, v9)
	v0 = fadd(v0, v4)
	(v4, v5, v6, v7) = sample2d(detail, v8, v9)
	v0 = fadd(v0, v4)
	(v4, v5, v6, v7) = sample2d(shadow, v8, v9)
	v1 = v4
	v2 = 0
	v3 = 1065353216
	end_shader
end
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, programs
			addr.near @a1, arena
			invoke rt.run
			a0 := r0
			invoke proc.exit
		end
	end
align 8
programs:
qword bt.ProgramKind.PROG_KIND | (bt.IsaId.ISA_KIND << 32), k_vs, k_vs.SIZE, 0, 0, 0, 0, 0
qword bt.ProgramKind.PROG_KIND | (bt.IsaId.ISA_KIND << 32), k_f15, k_f15.SIZE, 0, 0, 0, 0, 0
qword bt.ProgramKind.PROG_KIND | (bt.IsaId.ISA_KIND << 32), k_f16, k_f16.SIZE, 0, 0, 0, 0, 0
qword bt.ProgramKind.PROG_KIND | (bt.IsaId.ISA_KIND << 32), k_layer, k_layer.SIZE, 0, 0, 0, 0, 0
qword bt.ProgramKind.PROG_KIND | (bt.IsaId.ISA_KIND << 32), k_f255, k_f255.SIZE, 0, 0, 0, 0, 0
align 256
k_vs: emit vs as gpu.target
align 256
k_f15: emit f15 as gpu.target
align 256
k_f16: emit f16 as gpu.target
align 256
k_layer: emit layer as gpu.target
align 256
k_f255: emit f255 as gpu.target
emit mem.text
emit proc.text
emit auto.core
emit sc.text
emit rt.text
text_end:
align 4096
arena:
bss_end = arena + 65536
EOF
# Use the compiler's canonical Hydro loader: never create a tracked generated companion.
for spec in 'shader_ir SHADER_IR SHADER_IR' 'cpu_x64_sse2 NATIVE CPU_SSE2' 'cpu_x64_avx2 NATIVE CPU_AVX2'; do
	read -r gpu kind isa <<< "$spec"
	sed "s/PROG_KIND/$kind/g; s/ISA_KIND/$isa/g" "$TMP/main.asm" > "$TMP/main_$gpu.asm"
	# Compile Hydro through Sapphire so this test also exercises the updated compiler.
	"$SAP" build --target sysv_x64 --gpu "$gpu" "$TMP/main_$gpu.asm" -o "$TMP/run_$gpu"
	chmod +x "$TMP/run_$gpu"
	"$TMP/run_$gpu"
	echo "PASS: $gpu sparse layered shadow, slots 15/16 distinct, sampled slot 255, PSO rejects 256"
done
if command -v qemu-aarch64 >/dev/null 2>&1; then
	sed 's/PROG_KIND/NATIVE/g; s/ISA_KIND/CPU_NEON/g' "$TMP/main.asm" > "$TMP/main_neon.asm"
	"$SAP" build --target aapcs64 --gpu cpu_a64_neon "$TMP/main_neon.asm" -o "$TMP/run_neon"
	chmod +x "$TMP/run_neon"
	qemu-aarch64 "$TMP/run_neon"
	echo 'PASS: cpu_a64_neon sparse layered shadow, slots 15/16 distinct, sampled slot 255, PSO rejects 256'
fi
cat > "$TMP/source.asm" <<EOF
shader fragment bad
 texture shadow @ 256
 end_shader
end
emit bad as shader_ir
EOF
if "$SAP" build --target sysv_x64 "$TMP/source.asm" -o "$TMP/source" >"$TMP/source.log" 2>&1; then echo 'FAIL: source accepted slot 256'; exit 1; fi
grep -q 'effective limit 256; maximum index 255' "$TMP/source.log"
echo 'PASS: source rejects slot 256 (effective limit 256, maximum 255)'
cat > "$TMP/gather.asm" <<'EOF'
shader fragment bad
 texture shadow @ 16
 v4 = 1056964608
 v5 = 1056964608
 (v0,v1,v2,v3) = gather2d(shadow,v4,v5,0)
 end_shader
end
emit bad as shader_ir
EOF
if "$SAP" build --target sysv_x64 "$TMP/gather.asm" -o "$TMP/gather" >"$TMP/gather.log" 2>&1; then echo 'FAIL: gather2d accepted slot 16'; exit 1; fi
grep -q 'gather2d shader texture slot outside packed range (effective limit 16; maximum index 15)' "$TMP/gather.log"
echo 'PASS: assembly gather2d rejects slot 16 before packing'
cat > "$TMP/direct.hydro" <<'EOF'
module_version 1, 0, 0
import "std/gpu/shader_ir.hydro" as ir
import "std/gpu/cpu/x64_sse2.hydro" as sse
import "std/gpu/cpu/x64_avx2.hydro" as avx
import "std/gpu/adreno/ir3.hydro" as adreno
import "std/gpu/spirv.hydro" as spv
import "std/gpu/apple/msl.hydro" as msl
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/os/vm.asm" as vm
import "std/bifrost/drivers/shader_lower.asm" as lower
region text
asm [=[	emit_once ir.text
	emit_once sse.text
	emit_once avx.text
	emit_once adreno.text
	emit_once spv.text
	emit_once msl.text
	emit_once lower.all_lowerers
	emit_once core.text
	emit_once vm.text]=]
function signature(code: *const u8, length: u64, expected: u32): bool
	local found: u32 = 0
	for i in 0 ..< length - 7 do
		if code[i] == 0x48 and code[i + 1] == 0x89 and code[i + 2] == 0xDF and code[i + 3] == 0xBE then
			if code[i + 4] == 255 and code[i + 5] == 0 and code[i + 6] == 0 and code[i + 7] == 0 then found = found + 1 end
		end
	end
	return found == expected
end
export function run(): i32
	local ops: [3]ir.ShaderIrOp
	local builder: ir.ShaderIr
	if not ir.init(&builder, &ops[0], 3, 1, 1, 1) then return 1 end
	builder.num_bufs = ir.SH_STAGE_FRAGMENT << 8
	if not ir.mov_imm(&builder, 10, 0xBEDF8948) or not ir.sample_tex2d(&builder, 0, 4, 5, 255) or not ir.end_shader(&builder) then return 2 end
	local code: [32768]u8
	local art: ir.ShaderArtifact
	if sse.lower(&builder, &code[0], 32768, &art) < 0 or not signature(&code[0], art.code_bytes, 4) then return 3 end
	if avx.lower(&builder, &code[0], 32768, &art) < 0 or not signature(&code[0], art.code_bytes, 8) then return 4 end
	local i: u64 = 0
	local found = false
	while i + 3 < art.code_bytes do
		if code[i] == 0x48 and code[i + 1] == 0x89 and code[i + 2] == 0xDF and code[i + 3] == 0xBE then found = true end
		i = i + 1
	end
	if not found then return 5 end
	ops[1].op = ir.SH_OP_SAMPLE_TEX2D_LZ as u8
	if sse.lower(&builder, &code[0], 32768, &art) < 0 or not signature(&code[0], art.code_bytes, 4) then return 12 end
	if avx.lower(&builder, &code[0], 32768, &art) < 0 or not signature(&code[0], art.code_bytes, 8) then return 13 end
	ops[1].op = ir.SH_OP_SAMPLE_TEX2D as u8
	ops[1].imm32 = 256
	if sse.lower(&builder, &code[0], 32768, &art) >= 0 or avx.lower(&builder, &code[0], 32768, &art) >= 0 then return 6 end
	ops[1].imm32 = 16
	local failed, slot = ir.native_texture_slot(&ops[0], 3, 16)
	if failed ~= 1 or slot ~= 16 or adreno.TEX_MAX ~= 16 or msl.TEX_MAX ~= 16 then return 7 end
	if adreno.lower(&builder, (&code[0]) as *u64, 4096, &art) ~= 0 then return 8 end
	if msl.lower(&builder, &code[0], 32768, &art) >= 0 then return 9 end
	local prog: bt.Program = { kind = bt.ProgramKind.SHADER_IR, code_ptr = (&ops[0]) as u64, code_bytes = 24, ..0 }
	local info: [5]u32
	local native: bt.Program
	local desc: lower.ResolveDesc = { prog = (&prog) as u64, scratch_code = (&code[0]) as u64, scratch_cap = 32768, target_kind = bt.BACKEND_AMD, stage = ir.SH_STAGE_FRAGMENT, slot_info = (&info[0]) as u64, ..0 }
	if lower.resolve_program(&desc, &native) ~= bt.ERR_UNSUPPORTED or info[0] ~= 16 or info[1] ~= 16 or info[2] ~= 2 or info[3] ~= bt.BACKEND_AMD or info[4] ~= ir.SH_OP_SAMPLE_TEX2D then return 14 end
	local failed4, slot4 = ir.native_texture_slot(&ops[0], 3, 4)
	if failed4 ~= 1 or slot4 ~= 16 or spv.TEX_MAX ~= 4 or spv.lower(&builder, (&code[0]) as *u32, 8192, &art) ~= 0 then return 10 end
	ops[1].imm32 = 0xFFFFFFFF
	local failedmax, slotmax = ir.native_texture_slot(&ops[0], 3, 16)
	if failedmax ~= 1 or slotmax ~= 0xFFFFFFFF then return 11 end
	return 0
end
end
EOF
cat > "$TMP/direct.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "$TMP/direct.hydro" as direct
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
 do
  let a0 @ abi.arg0, r0 @ abi.ret0
  frame save abi.lr, align 16
   invoke direct.run
   a0 := r0
   invoke proc.exit
  end
 end
emit direct.text
emit proc.text
text_end:
align 4096
bss_end = text_end + 4096
EOF
"$SAP" build --target sysv_x64 "$TMP/direct.asm" -o "$TMP/direct"
chmod +x "$TMP/direct"
"$TMP/direct"
echo 'PASS: direct SSE2/AVX2 preserve 0xBEDF8948; native Adreno/MSL/SPIR-V reject with exact slot/limit'
for target in adreno_a7xx spirv10 apple_msl amd_rdna2 amd_rdna3; do
	cat > "$TMP/native.asm" <<EOF
shader fragment bad
 texture shadow @ 16
 v4 = 1056964608
 v5 = 1056964608
 (v0,v1,v2,v3) = sample2d(shadow,v4,v5)
 end_shader
end
emit bad as $target
EOF
	if "$SAP" build --target sysv_x64 "$TMP/native.asm" -o "$TMP/native" >"$TMP/native.log" 2>&1; then echo "FAIL: $target accepted slot 16"; exit 1; fi
	if [ "$target" = spirv10 ]; then grep -q 'effective limit 4' "$TMP/native.log"; else grep -Eq 'effective limit 16|lowering failed|shader operation unsupported' "$TMP/native.log"; fi
	echo "PASS: $target rejects slot 16 explicitly"
done
if [ "${BIFROST_LIVE_AMD:-0}" = 1 ]; then
	printf '%s\n' 'Live AMD high-slot sampling is unsupported; checking 20-entry descriptor capacity and live low-slot rendering.'
	SAPPHIRE="$SAP" SAP="$SAP" bash "$ROOT/tests/test_bifrost_253_259.sh"
fi
