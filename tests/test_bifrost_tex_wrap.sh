#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bifrost_tex_wrap.XXXXXX")"
trap 'if [ "${KEEP_TMP:-0}" = 1 ]; then echo "Temporary files: $TMP"; else rm -rf "$TMP"; fi' EXIT

python3 - "$TMP" "$ROOT" <<'PY'
import struct, sys
from pathlib import Path
sys.path.insert(0, sys.argv[2] + '/tools')
from blake3_reference import blake3
p = Path(sys.argv[1])
def crc(data):
    c = 0xffffffff
    for b in data:
        c ^= b
        for _ in range(8): c = (c >> 1) ^ (0x82f63b78 if c & 1 else 0)
    return c ^ 0xffffffff
pixels = bytes((255,0,0,255, 0,255,0,255, 0,0,255,255, 255,255,255,255))
h = bytearray(128)
struct.pack_into('<IHHIIII', h, 0, 0x31584554, 1, 9, 0, 2, 2, 1)
h[0x18] = h[0x1a] = h[0x1b] = h[0x1f] = 1
h[0x1c] = 0; h[0x1d] = 2; h[0x1e] = 0
struct.pack_into('<QQQQ', h, 0x20, 4096, 4160, 16, 4176)
h[0x7c] = 12
body = bytearray(80)
struct.pack_into('<QIIBBHIII', body, 0, 4160, 16, 16, 0, 0, 0, 8, 16, crc(pixels))
body[64:] = pixels
h[0x58:0x78] = blake3(body)
struct.pack_into('<I', h, 0x78, crc(h[:0x78] + h[0x7c:0x80]))
tex = h + bytes(4096-128) + body
(p/'image.tex').write_bytes(tex)
# SPK1 with one uncompressed blob; the TEX1 file itself is the blob payload.
page = 4096; meta_off = page; payload_off = page*2; meta_bytes = 192
pack = bytearray(payload_off + len(tex))
struct.pack_into('<IHBBIIQQQQQII', pack, 0, 0x314b5053, 1, 12, 0, 0, 65536, meta_off, meta_bytes, payload_off, len(tex), len(pack), 1, 0)
struct.pack_into('<I', pack, 60, crc(pack[:60]))
name = b'image.tex'
struct.pack_into('<QQQQQIHHIII', pack, meta_off, meta_off+64, meta_off+88, meta_off+160, meta_off+160, len(name), 1, 0, 0, 0, 0, 0)
struct.pack_into('<QIHHII', pack, meta_off+64, int.from_bytes(blake3(name)[:8], 'little'), 0, len(name), 0, 0, 0)
pack[meta_off+88:meta_off+120] = blake3(tex)
struct.pack_into('<QQQII BBHI', pack, meta_off+120, len(tex), payload_off, len(tex), 0, 0, 0, 0, 0, 0)
pack[meta_off+160:meta_off+160+len(name)] = name
struct.pack_into('<I', pack, meta_off+56, crc(pack[meta_off:meta_off+56] + bytes(4) + pack[meta_off+60:meta_off+meta_bytes]))
pack[payload_off:] = tex
(p/'image.spk').write_bytes(pack)
PY

cat > "$TMP/wrap.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.hydro" as sc
import "std/bifrost/ergo_pack_tex.hydro" as ep
import "std/bifrost/sampler.hydro" as sm
import "std/image/tex.hydro" as tex
import "std/gpu/cpu/abi.hydro" as cabi

export struct Shaders
	vs: bt.Program
	fs: bt.Program
end
export struct Args
	kind: u32
	power: u32
	sh: *const Shaders
	arena: u64
	tex: *const u8
	tex_len: u64
	pack: *const u8
	pack_len: u64
end
export struct Report
	pixels: [16]u32
	fail: u32
end
struct Vert
	x: f32
	y: f32
	u: f32
	v: f32
end
region text
function qword(v: *Vert, i: u32, u: f32, uv: f32)
	local px = ((i % 8) as f32) * 16.0
	local py = ((i / 8) as f32) * 16.0
	local x0 = px / 64.0 - 1.0
	local x1 = (px + 16.0) / 64.0 - 1.0
	local y0 = 1.0 - py / 16.0
	local y1 = 1.0 - (py + 16.0) / 16.0
	v[0] = { x = x0, y = y0, u = u, v = uv }
	v[1] = { x = x1, y = y0, u = u, v = uv }
	v[2] = { x = x1, y = y1, u = u, v = uv }
	v[3] = v[0]
	v[4] = v[2]
	v[5] = { x = x0, y = y1, u = u, v = uv }
end
function view(t: *const bt.Texture, h: *const tex.TexHeader, out: *sc.Texture2D, wrap: u32): i32
	local rc = sc.texture2d_from_header(t, h, out)
	if rc ~= bt.OK then return rc end
	out.min_filter = sc.NEAREST_FILTER
	out.mag_filter = sc.NEAREST_FILTER
	out.generate_mipmaps = 0
	out.wrap = wrap
	return bt.OK
end
export function run(a: *const Args, out: *Report): i32
	local dev: bt.Device
	local dd: bt.DeviceDesc = { kind = a.kind, power = a.power, flags = bt.DEV_FLAG_REQUIRE_GFX, mem = a.arena, mem_bytes = 65536, ..0 }
	if bfa.open(&dev, &dd) ~= bt.OK then return 1 end
	local cap: bt.Caps
	if bf.caps(&dev, &cap) ~= bt.OK then return 2 end
	if cap.kind ~= bt.BACKEND_CPU and cap.kind ~= bt.BACKEND_AMD then return 3 end
	local hdr: tex.TexHeader
	local texture: bt.Texture
	local scratch: [4096]u8
	local ud: ep.TexUploadDesc = { dev = &dev, tex_buf = a.tex, tex_len = a.tex_len, mip_level = 0, mem_flags = bt.MEM_UPLOAD | bt.MEM_GPU, scratch = &scratch[0], scratch_cap = 4096, out_tex = &texture, out_hdr = &hdr }
	if ep.tex_load_memory(&ud) ~= bt.OK then return 4 end
	local rc, wrap = sm.tex_wrap(&hdr)
	if rc ~= bt.OK or wrap ~= sm.wrap_uv(bt.WRAP_REPEAT, bt.WRAP_CLAMP) then return 5 end
	local v: sc.Texture2D
	if sc.texture2d_from_header(&texture, &hdr, &v) ~= bt.OK or v.wrap ~= wrap then return 6 end
	local h2 = hdr
	h2.wrap_u = tex.TEX_WRAP_CLAMP_EDGE; h2.wrap_v = tex.TEX_WRAP_REPEAT
	local swapped_rc, swapped = sm.tex_wrap(&h2)
	if swapped_rc ~= bt.OK or swapped ~= sm.wrap_uv(bt.WRAP_CLAMP, bt.WRAP_REPEAT) then return 7 end
	h2.wrap_v = 4
	local invalid_rc, invalid_wrap = sm.tex_wrap(&h2)
	if invalid_rc ~= bt.ERR_INVALID then return 46 end
	h2.wrap_v = tex.TEX_WRAP_REPEAT
	local mirror: u32 = sm.wrap_uv(bt.WRAP_MIRROR, bt.WRAP_MIRROR)
	local border: u32 = sm.wrap_uv(bt.WRAP_BORDER, bt.WRAP_BORDER)
	local opaque: u32 = border | (bt.BORDER_OPAQUE_BLACK << bt.WRAP_BORDER_SHIFT)
	local white: u32 = border | (bt.BORDER_OPAQUE_WHITE << bt.WRAP_BORDER_SHIFT)
	local mixed_border: u32 = sm.wrap_uv(bt.WRAP_BORDER, bt.WRAP_REPEAT)
	local mixed_mirror: u32 = sm.wrap_uv(bt.WRAP_MIRROR, bt.WRAP_CLAMP)
	local views: [16]sc.Texture2D
	local modes: [16]u32
	local us: [16]f32
	local vs: [16]f32
	modes[0] = wrap; modes[1] = swapped; modes[2] = wrap; modes[3] = swapped
	modes[4] = bt.WRAP_REPEAT; modes[5] = bt.WRAP_CLAMP; modes[6] = bt.WRAP_REPEAT; modes[7] = bt.WRAP_CLAMP
	modes[8] = mirror; modes[9] = mirror; modes[10] = border; modes[11] = border
	modes[12] = mixed_border; modes[13] = mixed_mirror; modes[14] = opaque; modes[15] = white
	us[0] = 1.25; vs[0] = 1.25; us[1] = 1.25; vs[1] = 1.25
	us[2] = -0.25; vs[2] = -0.25; us[3] = -0.25; vs[3] = -0.25
	us[4] = 1.25; vs[4] = 1.25; us[5] = 1.25; vs[5] = 1.25
	us[6] = -0.25; vs[6] = -0.25; us[7] = -0.25; vs[7] = -0.25
	us[8] = 1.25; vs[8] = 1.25; us[9] = -0.25; vs[9] = -0.25
	us[10] = 1.25; vs[10] = 0.25; us[11] = -0.25; vs[11] = 0.25
	us[12] = 1.25; vs[12] = 1.25; us[13] = 1.75; vs[13] = 1.25
	us[14] = -0.25; vs[14] = 0.25; us[15] = -0.25; vs[15] = 0.25
	for i in 0 ..< 16 do
		if view(&texture, &hdr, &views[i], modes[i]) ~= bt.OK then return 8 end
	end
	local rt: bt.Texture
	local td: bt.TextureDesc = { width = 128, height = 32, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, mip_levels = 1, ..0 }
	if bf.new_texture(&dev, &td, &rt) ~= bt.OK then return 9 end
	local vb_slab: bt.Slab
	local tbl_slab: bt.Slab
	local ib_slab: bt.Slab
	if bf.alloc_slab(&dev, 4096, bt.MEM_UPLOAD | bt.MEM_GPU, &vb_slab) ~= bt.OK then return 10 end
	if bf.alloc_slab(&dev, 8192, bt.MEM_UPLOAD | bt.MEM_GPU, &tbl_slab) ~= bt.OK then return 11 end
	if bf.alloc_slab(&dev, 262144, bt.MEM_UPLOAD | bt.MEM_GPU, &ib_slab) ~= bt.OK then return 12 end
	local vb: bt.Buffer
	local ib: bt.Buffer
	local table: bt.Buffer
	local packed: bt.Buffer
	bf.slice_buffer(&vb_slab, 0, 4096, &vb)
	bf.slice_buffer(&ib_slab, 0, 262144, &ib)
	bf.slice_buffer(&tbl_slab, 4096, 4096, &packed)
	if sc.texture2d_bind_table(&dev, &packed, &views[0], 2) ~= bt.OK then return 13 end
	local verts = vb.cpu_va as *Vert
	for i in 0 ..< 16 do
		local idx = i as u32
		qword(&verts[i * 6], idx, us[i], vs[i])
		bf.slice_buffer(&tbl_slab, (i as u64) * 256, 256, &table)
		if sc.texture2d_bind_table(&dev, &table, &views[i], 1) ~= bt.OK then return 14 end
		if cap.kind == bt.BACKEND_CPU and i == 0 then
			local flags = ((table.cpu_va + 24) as *const u32).*
			if flags ~= ((wrap << 9) | 2) then out.fail = flags; return 41 end
			local ctx: cabi.CpuWaveCtx = { tex_descs = table.cpu_va, ..0 }
			local uv: [6]f32
			uv[0] = 1.25; uv[1] = 1.25
			local color: [4]f32
			cabi.sample2d_lod_helper(&ctx, 0, (&uv[0]) as *const u32, (&color[0]) as *u32)
			if color[2] ~= 1.0 or color[0] ~= 0.0 then return 42 end
		end
	end
	local pipe: bt.Handle
	local gd: bt.GfxDesc = { vs = a.sh.vs, fs = a.sh.fs, color_count = 1, cull = bt.CULL_NONE, vb_stride = 16, ..0 }
	gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&dev, &gd, &pipe) ~= bt.OK then return 15 end
	local cmd: bt.Cmd
	local pass: bt.Pass = { color_count = 1, ..0 }
	pass.color[0].tex = rt.handle; pass.color[0].load = bt.LOAD_CLEAR; pass.color[0].clear_a = 1.0
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 16 end
	if bf.begin_pass(&cmd, &pass) ~= bt.OK then return 17 end
	local ph = (pipe.id as u64) | ((pipe.gen as u64) << 32)
	if bf.bind(&cmd, ph) ~= bt.OK then return 18 end
	local vp: bt.Viewport = { x = 0, y = 0, w = 128, h = 32 }
	if bf.viewport(&cmd, &vp) ~= bt.OK then return 19 end
	local dr: bt.Draw = { pipeline = pipe, vb_va = vb.gpu_va, vb_stride = 16, count = 6, instances = 1, ..0 }
	for i in 0 ..< 16 do
		dr.vb_va = vb.gpu_va + (i as u64) * 96
		dr.tex_table_va = tbl_slab.gpu_va + (i as u64) * 256
		local draw_rc = bf.draw(&cmd, &dr)
		if draw_rc ~= bt.OK then out.fail = cmd.cursor as u32; return 210 + (i as i32) end
	end
	if bf.end_pass(&cmd) ~= bt.OK then return 21 end
	if bf.barrier(&cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 22 end
	if bf.finish(&cmd) ~= bt.OK then return 23 end
	local fence: bt.Fence
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 24 end
	if bf.wait(&dev, &fence, 0xffffffffffffffff) ~= bt.OK then return 25 end
	local expected: [16]u32
	expected[0] = 0xFF0000FF; expected[1] = 0xFF00FF00; expected[2] = 0xFF00FF00; expected[3] = 0xFF0000FF
	expected[4] = 0xFFFF0000; expected[5] = 0xFFFFFFFF; expected[6] = 0xFFFFFFFF; expected[7] = 0xFFFF0000
	expected[8] = 0xFFFFFFFF; expected[9] = 0xFFFF0000; expected[10] = 0; expected[11] = 0
	expected[12] = 0; expected[13] = 0xFF0000FF; expected[14] = 0xFF000000; expected[15] = 0xFFFFFFFF
	local failed: i32 = 0
	for i in 0 ..< 16 do
		local idx = i as u32
		local row = (rt.cpu_va + ((idx / 8) * 16 + 8) as u64 * (rt.pitch as u64)) as *const u32
		out.pixels[i] = row[((idx % 8) * 16 + 8) as usize]
		if out.pixels[i] ~= expected[i] and failed == 0 then out.fail = idx + 100; failed = 100 + (idx as i32) end
	end
	if failed ~= 0 then return failed end
	local pack: ep.AssetPack
	local source: ep.PackSource
	if ep.pack_open_single(&pack, &source, a.pack, a.pack_len) ~= bt.OK then return 27 end
	local pt: bt.Texture
	local pd: ep.PackTexLoadDesc = { dev = &dev, key_kind = ep.PACK_TEX_BY_PATH, key_len = 9, key_ptr = &a.pack[0], mip_level = 0, mem_flags = bt.MEM_UPLOAD | bt.MEM_GPU, scratch = &scratch[0], scratch_cap = 4096, out_tex = &pt, out_hdr = &h2 }
	local name: [9]u8
	name[0] = 105; name[1] = 109; name[2] = 97; name[3] = 103; name[4] = 101; name[5] = 46; name[6] = 116; name[7] = 101; name[8] = 120
	pd.key_ptr = &name[0]
	if ep.pack_load_tex(&pack, &pd) ~= bt.OK or h2.wrap_u ~= tex.TEX_WRAP_REPEAT or h2.wrap_v ~= tex.TEX_WRAP_CLAMP_EDGE then return 28 end
	if bf.free_texture(&dev, &pt) ~= bt.OK then return 29 end
	local explicit: u32 = bt.WRAP_CLAMP
	if ep.pack_load_tex_override(&pack, &pd, &explicit) ~= bt.OK then return 30 end
	if bf.free_texture(&dev, &pt) ~= bt.OK then return 31 end
	explicit = bt.WRAP_REPEAT
	if bf.free_texture(&dev, &texture) ~= bt.OK then return 42 end
	if ep.tex_load_memory_override(&ud, &explicit) ~= bt.OK then return 43 end
	if bf.free_texture(&dev, &texture) ~= bt.OK then return 44 end
	if ep.tex_load_memory(&ud) ~= bt.OK then return 45 end
	local cache: ep.TexResidencyCache
	local entry: [1]ep.TexResidencyEntry
	if ep.pack_tex_cache_init(&cache, &entry[0], 1) ~= bt.OK then return 32 end
	local slot: u32
	local cd: ep.TexCacheAcquireDesc = { dev = &dev, pack = &pack, key_kind = ep.PACK_TEX_BY_PATH, key_len = 9, key_ptr = &name[0], mip_level = 0, mem_flags = bt.MEM_UPLOAD | bt.MEM_GPU, scratch = &scratch[0], scratch_cap = 4096, out_slot = &slot }
	if ep.pack_tex_cache_acquire(&cache, &cd) ~= bt.OK then return 33 end
	local resident = &entry[0].tex
	if sc.texture2d_from_header(resident, &entry[0].hdr, &v) ~= bt.OK or v.wrap ~= wrap then return 34 end
	if ep.pack_tex_cache_acquire(&cache, &cd) ~= bt.OK or resident ~= &entry[0].tex or cache.count ~= 1 or entry[0].refcount ~= 2 then return 35 end
	if ep.pack_tex_cache_release(&cache, slot) ~= bt.OK or ep.pack_tex_cache_release(&cache, slot) ~= bt.OK then return 36 end
	ep.pack_tex_cache_destroy(&cache, &dev)
	if bf.free_texture(&dev, &rt) ~= bt.OK or bf.free_texture(&dev, &texture) ~= bt.OK then return 37 end
	if bf.free_pipeline(&dev, ph) ~= bt.OK then return 38 end
	if bf.free_slab(&dev, &vb_slab) ~= bt.OK or bf.free_slab(&dev, &tbl_slab) ~= bt.OK or bf.free_slab(&dev, &ib_slab) ~= bt.OK then return 39 end
	if dev.res_alive ~= 0 then out.fail = dev.res_alive; return 40 end
	bf.close(&dev)
	return 0
end
end
EOF
"$HYDRO" compile --reproducible -I "$ROOT" "$TMP/wrap.hydro" -o "$TMP/wrap.asm"

cat > "$TMP/main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "$TMP/wrap.asm" as rt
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
shader fragment fs
	texture tex0 @ 0
	v4 = bary(0)
	v5 = bary_last(1)
	(v0, v1, v2, v3) = sample2d(tex0, v4, v5)
	end_shader
end
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, locals(args: rt.Args, report: rt.Report), align 16
			addr_stack @a0, frame.args
			a1 = 0
			a2 = rt.Args.SIZE
			invoke smem.set
			addr_stack @a0, frame.report
			a1 = 0
			a2 = rt.Report.SIZE
			invoke smem.set
			addr.near @t0, shaders
			mem64[stack + frame.args + rt.Args.sh] = t0
			addr.near @t0, arena
			mem64[stack + frame.args + rt.Args.arena] = t0
			addr.near @t0, image
			mem64[stack + frame.args + rt.Args.tex] = t0
			t0 = 4176
			mem64[stack + frame.args + rt.Args.tex_len] = t0
			addr.near @t0, pack
			mem64[stack + frame.args + rt.Args.pack] = t0
			t0 = 12368
			mem64[stack + frame.args + rt.Args.pack_len] = t0
			t0:32 = BACKEND
			mem32[stack + frame.args + rt.Args.kind] = t0:32
			addr_stack @a0, frame.args
			addr_stack @a1, frame.report
			invoke rt.run
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end
			a0 = 0
			invoke osproc.exit
		end
	end
align 16
shaders:
if_gpu amd_rdna2
	qword k_vs, k_vs.SIZE, 0, 0, 0, 0, 0, 0
	qword k_fs, k_fs.SIZE, 0, 0, 0, 0, 0, 0
else
	qword VS_DATA
	qword FS_DATA
end
align 256
k_vs: emit vs as gpu.target
align 256
k_fs: emit fs as gpu.target
emit smem.text
emit osproc.text
emit bfa.core
emit ergo.tex2d
emit ergo.pack_tex_deps
emit ergo.pack_tex
emit rt.text
align 16
image: incbin "$TMP/image.tex"
align 16
pack: incbin "$TMP/image.spk"
text_end:
align 4096
arena:
bss_end = arena + 0x400000
EOF
# Use generated shader labels in the fixed 64-byte Program layout (kind/ISA, code pointer/bytes, metadata).
for spec in 'cpu_x64_sse2 sysv_x64 CPU' 'cpu_x64_avx2 sysv_x64 CPU' 'shader_ir sysv_x64 CPU'; do
	read -r gpu target kind <<< "$spec"
	sed "s/BACKEND/bt.BACKEND_$kind/g" "$TMP/main.asm" > "$TMP/main_$gpu.asm"
	# The shader program fields are filled below via a portable source edit, not handwritten offsets.
	if [ "$gpu" = shader_ir ]; then isa=bt.ISA_SHADER_IR; pk=bt.ProgramKind.SHADER_IR; else isa=bt.ISA_CPU_SSE2; pk=bt.ProgramKind.NATIVE; if [ "$gpu" = cpu_x64_avx2 ]; then isa=bt.ISA_CPU_AVX2; fi; fi
	if [ "$gpu" = shader_ir ]; then sed -i "s/qword VS_DATA/qword $pk, k_vs, k_vs.SIZE, 0, 0, 0, 0, 0/; s/qword FS_DATA/qword $pk, k_fs, k_fs.SIZE, 0, 0, 0, 0, 0/" "$TMP/main_$gpu.asm"; else sed -i "s/qword VS_DATA/qword $pk | ($isa << 32), k_vs, 0, 0, 0, 0, 0, 0/; s/qword FS_DATA/qword $pk | ($isa << 32), k_fs, 0, 0, 0, 0, 0, 0/" "$TMP/main_$gpu.asm"; fi
	# AMD's Program kind/ISA default to zero; populate the native shader metadata explicitly.
	"$SAP" build --target "$target" --gpu "$gpu" "$TMP/main_$gpu.asm" -o "$TMP/run_$gpu"
	chmod +x "$TMP/run_$gpu"
	"$TMP/run_$gpu"
	echo "PASS: $gpu TEX1 mixed U/V, negative, mirror, border, shared views and pack/cache"
done
if command -v qemu-aarch64 >/dev/null 2>&1; then
	sed 's/BACKEND/bt.BACKEND_CPU/g; s/qword VS_DATA/qword bt.ProgramKind.NATIVE | (bt.ISA_CPU_NEON << 32), k_vs, 0, 0, 0, 0, 0, 0/; s/qword FS_DATA/qword bt.ProgramKind.NATIVE | (bt.ISA_CPU_NEON << 32), k_fs, 0, 0, 0, 0, 0, 0/' "$TMP/main.asm" > "$TMP/main_neon.asm"
	"$SAP" build --target aapcs64 --gpu cpu_a64_neon "$TMP/main_neon.asm" -o "$TMP/run_neon"
	chmod +x "$TMP/run_neon"
	qemu-aarch64 "$TMP/run_neon"
	echo 'PASS: CPU AArch64 NEON TEX1 wrap parity'
fi
if grep -q 0x1002 /sys/class/drm/card*/device/vendor 2>/dev/null; then
	sed 's/BACKEND/bt.BACKEND_AMD/g' "$TMP/main.asm" > "$TMP/main_amd.asm"
	# AMD shader words: kind=0, ISA=0, pointer, bytes, full_regs, const_vec4s.
	sed -i 's/qword k_vs, k_vs.SIZE, 0, 0, 0, 0, 0, 0/qword 0, k_vs, k_vs.SIZE, k_vs.FULLREGS << 32, k_vs.CONSTVEC4S, 0, 0, 0/; s/qword k_fs, k_fs.SIZE, 0, 0, 0, 0, 0, 0/qword 0, k_fs, k_fs.SIZE, k_fs.FULLREGS << 32, k_fs.CONSTVEC4S, 0, 0, 0/' "$TMP/main_amd.asm"
	"$SAP" build --target sysv_x64 --gpu amd_rdna2 "$TMP/main_amd.asm" -o "$TMP/run_amd"
	chmod +x "$TMP/run_amd"
	"$TMP/run_amd"
	echo 'PASS: AMD RDNA2 TEX1 wrap parity'
else
	echo 'SKIP: AMD hardware unavailable'
fi
