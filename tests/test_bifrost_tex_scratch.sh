#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bifrost_tex_scratch.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/scratch.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo_pack_tex.hydro" as ep
import "std/image/tex.hydro" as tex
import "std/storage/spk.hydro" as spk
import "std/compress/corphish.hydro" as crph

region text
// Keep real CPU allocation and upload but withdraw native block sampling.
export function linear_only(dev: *const bt.Device, out: *bt.Caps): i32
	out.* = { kind = bt.BACKEND_CPU, flags = bt.CAP_GFX, tex_pitch_align = 16, ..0 }
	return bt.OK
end

function image(d: *ep.TexUploadDesc, fmt: u16, width: u32, height: u32, codec: u8): i32
	local opts: tex.TexEncodeOpts = { pixel_format = fmt, dimension = tex.TEX_DIM_2D, width = width, height = height, depth_or_layers = 1, mip_count = 3, ..0 }
	local mips: [3]tex.TexMipInput
	for i in 0 ..< 3 do
		local q: tex.TexMipQuery = { pixel_format = fmt, dimension = tex.TEX_DIM_2D, width = width, height = height, depth_or_layers = 1, mip_level = i as u8 }
		local layout: tex.TexMipLayout
		if tex.mip_layout(&q, &layout) ~= tex.OK then return 1 end
		mips[i] = { data = &d.scratch[1048576], len = layout.total_bytes as u64, compression = codec, ..0 }
	end
	local size: usize
	local req: tex.TexEncodeReq = { opts = &opts, mips = &mips[0], dst = d.tex_buf as *u8, dst_cap = 262144, b3_scratch = &d.scratch[1200000], comp_scratch = &d.scratch[2097152], comp_cap = 16777216, out_bytes = &size }
	if tex.encode(&req) ~= tex.OK then return 2 end
	d.tex_len = size as u64
	return 0
end

function check(d: *ep.TexUploadDesc, mip: u32, bytes: u64, fmt: u32): i32
	d.mip_level = mip
	local work = d.scratch
	d.scratch = nil
	d.scratch_cap = 0
	local texture: bt.Texture = { width = 999, ..0 }
	local hdr: tex.TexHeader = { width = 999, ..0 }
	local need: ep.TexScratch
	if ep.tex_scratch_query(d, &need) ~= bt.OK then return 3 end
	if need.bytes ~= bytes or need.align ~= 64 or d.dev.res_alive ~= 0 then return 4 end
	d.out_tex = &texture
	d.out_hdr = &hdr
	if bytes > 0 then
		d.scratch = work
		d.scratch_cap = bytes - 1
		if ep.tex_load_memory(d) ~= bt.ERR_OOM then return 5 end
		if texture.width ~= 999 or hdr.width ~= 999 or d.dev.res_alive ~= 0 then return 6 end
	end
	work[bytes as usize] = 123
	d.scratch_cap = bytes
	if ep.tex_load_memory(d) ~= bt.OK then return 7 end
	if texture.format ~= fmt or work[bytes as usize] ~= 123 then return 8 end
	if mip == ep.TEX_MIP_ALL and texture.mip_levels ~= 3 then return 9 end
	if bf.free_texture(d.dev, &texture) ~= bt.OK then return 10 end
	d.scratch = work
	d.out_tex = nil
	d.out_hdr = nil
	return 0
end

function packed(d: *ep.TexUploadDesc, codec: u8): i32
	local cfg: spk.SpkBuildConfig = { out_buf = &d.scratch[524288], out_cap = 262144, work_buf = &d.scratch[2097152], work_cap = 16777216, max_entries = 1, max_blobs = 1, max_chunks = 4, strings_cap = 32, page_shift = 12, chunk_bytes = 65536, ..0 }
	local builder: spk.SpkBuilder
	if spk.spk_build_init(&builder, &cfg) ~= spk.SPK_OK then return 11 end
	local name: u8 = 97
	local add: spk.SpkBuildAddReq = { path = &name, path_len = 1, payload = d.tex_buf, payload_len = d.tex_len as usize, codec = codec, ..0 }
	if spk.spk_build_add(&builder, &add) ~= spk.SPK_OK then return 12 end
	local size: usize
	if spk.spk_build_finish(&builder, &size) ~= spk.SPK_OK then return 13 end
	local pack: ep.AssetPack
	local source: ep.PackSource
	if ep.pack_open_single(&pack, &source, cfg.out_buf, size as u64) ~= bt.OK then return 14 end
	local loc: ep.PackLoc
	if ep.pack_find_path(&pack, &name, 1, &loc) ~= bt.OK or loc.comp_kind ~= (codec as u32) then return 15 end
	local stage: ep.TexScratch
	local inner: ep.TexScratch
	local total: ep.TexScratch
	if ep.pack_tex_scratch_query(&pack, &loc, nil, &stage) ~= bt.OK then return 16 end
	local prefix: u64 = 0
	if codec ~= spk.SPK_COMP_NONE then prefix = (d.tex_len + 63) & 0xFFFFFFFFFFFFFFC0 end
	if stage.bytes < prefix then return 19 end
	local staged = d.*
	local read: ep.PackReadReq = { dst = d.scratch, dst_cap = prefix, scratch = &d.scratch[prefix as usize], scratch_cap = stage.bytes - prefix, out_ptr = &staged.tex_buf, out_len = &staged.tex_len, ..0 }
	if ep.pack_slice_or_read(&pack, &loc, &read) ~= bt.OK then return 16 end
	if ep.tex_scratch_query(&staged, &inner) ~= bt.OK then return 17 end
	if ep.pack_tex_scratch_query(&pack, &loc, &inner, &total) ~= bt.OK then return 18 end
	if codec ~= spk.SPK_COMP_NONE then
		inner.bytes = 0xFFFFFFFFFFFFFFFF
		if ep.pack_tex_scratch_query(&pack, &loc, &inner, &inner) ~= bt.ERR_OVERFLOW then return 20 end
	elseif stage.bytes ~= 0 then return 21 end
	local texture: bt.Texture = { width = 999, ..0 }
	local hdr: tex.TexHeader = { width = 999, ..0 }
	local pd: ep.PackTexLoadDesc = { dev = d.dev, key_ptr = &name, key_len = 1, mip_level = d.mip_level, scratch = d.scratch, scratch_cap = total.bytes - 1, out_tex = &texture, out_hdr = &hdr, ..0 }
	if ep.pack_load_tex(&pack, &pd) ~= bt.ERR_OOM then return 22 end
	if texture.width ~= 999 or hdr.width ~= 999 or d.dev.res_alive ~= 0 then return 23 end
	pd.scratch_cap = total.bytes
	if ep.pack_load_tex(&pack, &pd) ~= bt.OK then return 24 end
	if bf.free_texture(d.dev, &texture) ~= bt.OK then return 25 end
	return 0
end

export function run(arena: *u8, limited: u64): i32
	local dev: bt.Device
	local dd: bt.DeviceDesc = { kind = bt.BACKEND_CPU, flags = bt.DEV_FLAG_REQUIRE_GFX, mem = arena as u64, mem_bytes = 65536, ..0 }
	if bfa.open(&dev, &dd) ~= bt.OK then return 26 end
	local d: ep.TexUploadDesc = { dev = &dev, tex_buf = &arena[65536], scratch = &arena[327680], ..0 }
	if image(&d, tex.TEX_FMT_RGBA8, 9, 5, tex.TEX_COMP_NONE) ~= 0 then return 27 end
	local rc = check(&d, 1, 0, bt.FMT_RGBA8)
	if rc ~= 0 then return rc end
	rc = check(&d, ep.TEX_MIP_TAIL, 64, bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 30 end
	rc = check(&d, ep.TEX_MIP_ALL, 192, bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 40 end
	rc = packed(&d, spk.SPK_COMP_NONE)
	if rc ~= 0 then return rc end
	rc = packed(&d, spk.SPK_COMP_LZ4)
	if rc ~= 0 then return rc + 50 end
	rc = packed(&d, spk.SPK_COMP_CORPHISH)
	if rc ~= 0 then return rc + 80 end
	local need: ep.TexScratch
	d.mip_level = 3
	if ep.tex_scratch_query(&d, &need) ~= bt.ERR_INVALID then return 106 end
	d.mip_level = 0
	d.tex_len = d.tex_len - 1
	if ep.tex_scratch_query(&d, &need) ~= bt.ERR_INVALID then return 107 end
	d.tex_len = 0xFFFFFFFFFFFFFFFF
	if ep.tex_scratch_query(&d, &need) ~= bt.ERR_OVERFLOW then return 108 end
	if image(&d, tex.TEX_FMT_BC6H_UF16, 9, 5, tex.TEX_COMP_NONE) ~= 0 then return 109 end
	if ep.tex_scratch_query(&d, &need) ~= bt.ERR_UNSUPPORTED then return 110 end
	if image(&d, tex.TEX_FMT_RGBA8, 9, 5, tex.TEX_COMP_ZSTD) ~= 0 then return 111 end
	rc = check(&d, ep.TEX_MIP_ALL, 192 + (tex.TEX_ZSTD_DEC_SCRATCH_BYTES as u64), bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 112 end
	rc = packed(&d, spk.SPK_COMP_LZ4)
	if rc ~= 0 then return rc + 120 end
	if image(&d, tex.TEX_FMT_RGBA8, 128, 96, tex.TEX_COMP_CORPHISH) ~= 0 then return 146 end
	rc = check(&d, ep.TEX_MIP_ALL, crph.decompress_scratch_size(16) as u64, bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 147 end
	rc = check(&d, 1, crph.decompress_scratch_size(15) as u64, bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 157 end
	if image(&d, tex.TEX_FMT_BC1, 9, 5, tex.TEX_COMP_LZ4) ~= 0 then return 168 end
	rc = check(&d, ep.TEX_MIP_ALL, 64, bt.FMT_BC1)
	if rc ~= 0 then return rc + 169 end
	local ops = (dev.ops as *const bt.DriverOps).*
	ops.caps = limited
	dev.ops = &ops as u64
	rc = check(&d, ep.TEX_MIP_ALL, 256, bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 180 end
	rc = check(&d, 1, 128, bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 190 end
	if image(&d, tex.TEX_FMT_BC1, 9, 5, tex.TEX_COMP_ZSTD) ~= 0 then return 201 end
	rc = check(&d, ep.TEX_MIP_ALL, 64 + (tex.TEX_ZSTD_DEC_SCRATCH_BYTES as u64), bt.FMT_RGBA8)
	if rc ~= 0 then return rc + 202 end
	bf.close(&dev)
	return 0
end
end
EOF
cat > "$TMP/main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/image/tex.hydro" as tex
import "std/storage/spk.hydro" as spk
import "$TMP/scratch.hydro" as rt
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		addr.near @a0, arena
		addr.near @a1, rt.linear_only
		invoke rt.run
		a0 := result
		invoke osproc.exit
	end
emit smem.text
emit osproc.text
emit bfa.core
emit ergo.pack_tex_deps
emit ergo.pack_tex
emit tex.encode
emit spk.encode
emit rt.text
text_end:
align 4096
arena:
bss_end = arena + 0x1400000
EOF
for target in sysv_x64 aapcs64; do
	runner=()
	gpu=cpu_x64_sse2
	if [[ $target == aapcs64 ]]; then
		command -v qemu-aarch64 >/dev/null || continue
		runner=(qemu-aarch64)
		gpu=cpu_a64_neon
	fi
	"${SAPPHIRE:-./sapphire}" build --target "$target" --gpu "$gpu" "$TMP/main.asm" -o "$TMP/run"
	chmod +x "$TMP/run"
	"${runner[@]}" "$TMP/run"
	echo "PASS: $target TEX1 scratch planning, exact capacity and atomic failure"
done
