#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/test_scene_descriptive_assets.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# 1. Verify 0-byte import across all 6 ABIs for new descriptive modules and legacy modules
cat > "$TMP/import_all.asm" <<'EOF'
import "std/scene/model.hydro" as model
import "std/scene/texture.hydro" as texture
import "std/scene/shot.hydro" as shot
import "std/scene/mex.hydro" as mex
import "std/image/tex.hydro" as tex
import "std/scene/snapshot.hydro" as snapshot
EOF
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAP" build --target "$target" "$TMP/import_all.asm" -o "$TMP/import_$target.bin"
	test ! -s "$TMP/import_$target.bin"
done
echo "PASS: 0-byte import across all 6 ABIs (descriptive + legacy modules)"

# 2. Verify stdlib contracts and pin-safety on sysv_x64 and aapcs64
for mod in std/scene/model.hydro std/scene/texture.hydro std/scene/shot.hydro; do
	"$SAP" check --profile stdlib --target sysv_x64,aapcs64 "$mod" > "$TMP/check.log"
	[ "$(grep -Ec '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' "$TMP/check.log")" = 2 ]
done
echo "PASS: stdlib contract & pin-safety proofs (model, texture, shot)"

# 3. Generate valid .shot / .lsht fixtures (base + tinted ambient variant) via examples/scene_snapshot/fixture.py
python3 "$ROOT/examples/scene_snapshot/fixture.py" "$TMP/lsht"
cp "$TMP/lsht/v2_golden.bin" "$TMP/studio.shot"
cp "$TMP/lsht/v2_golden.bin" "$TMP/studio.lsht"
python3 - "$TMP/lsht/v2_golden.bin" "$TMP/studio_tinted.shot" "$ROOT/examples/scene_snapshot" <<'PY'
import pathlib, struct, sys
sys.path.insert(0, sys.argv[3])
import fixture
data = bytearray(pathlib.Path(sys.argv[1]).read_bytes())
# Set ambient.color = (0.5, 0.25, 0.5) at offset 92 and ambient.intensity = 1.0 at offset 104
struct.pack_into('<3f', data, 92, 0.5, 0.25, 0.5)
struct.pack_into('<f', data, 104, 1.0)
rc, _ = fixture.validate(data)
assert rc == 0, f"tinted shot failed validation: {rc}"
pathlib.Path(sys.argv[2]).write_bytes(data)
PY

# 4. Generate valid .model/.mex/.mexb (single-chunk, 2-chunk, flipped-UV) and .texture/.tex (uncompressed + ZSTD) via Hydro builder
cat > "$TMP/gen_assets.hydro" <<'EOF'
module_version 1, 0, 0
import "std/mem.hydro" as smem
import "std/math/f16.hydro" as half
import "std/scene/model.hydro" as model
import "std/scene/texture.hydro" as texture
import "std/os/fs.asm" as osfs

export struct GenBufs
	model_out: [4096]u8
	tex_out: [8192]u8
	b3_scratch: [4096]u8
	zstd_enc: [163840]u8
end

export struct GenPaths
	model_path: *const u8
	model_2chunk_path: *const u8
	model_uv_path: *const u8
	tex_path: *const u8
	tex_zstd_path: *const u8
end

region text
	function _put16(p: *u8, off: usize, v: u16)
		p[off] = (v & 0xFF) as u8
		p[off + 1] = (v >> 8) as u8
	end

	function _write_file(path: *const u8, data: *const u8, len: usize): i32
		if osfs.write_file_all(path, data, len) ~= 0 then return -1 end
		return 0
	end

	export function generate(b: *GenBufs, paths: *const GenPaths): i32
		local _p = smem.zero(b as *u8, sizeof(GenBufs))

		// Build 4-vertex quad .model with grid_exp = -2 (scale = 0.25) and VEXTRA UV4_F16
		local opts: model.BuildOpts
		_p = smem.zero((&opts) as *u8, sizeof(model.BuildOpts))
		opts.kind = model.KIND_MESH
		opts.flags = model.HDR_F_STATIC_MESH
		opts.grid_exp = -2
		opts.vertex_count = 4
		opts.vchunk_count = 1

		local chunk: model.VertexChunk
		_p = smem.zero((&chunk) as *u8, sizeof(model.VertexChunk))
		chunk.base_i32[0] = -3
		chunk.base_i32[1] = -3
		chunk.base_i32[2] = 0
		chunk.vertex_count = 4

		local vpos: [4]model.Vpos
		_p = smem.zero((&vpos[0]) as *u8, sizeof(model.Vpos) * 4)
		if model.encode_vpos(-3, -3, 2, &chunk, 0, &vpos[0]) ~= model.OK then return 1 end
		if model.encode_vpos( 3, -3, 2, &chunk, 0, &vpos[1]) ~= model.OK then return 2 end
		if model.encode_vpos( 3,  3, 2, &chunk, 0, &vpos[2]) ~= model.OK then return 3 end
		if model.encode_vpos(-3,  3, 2, &chunk, 0, &vpos[3]) ~= model.OK then return 4 end

		// VEXTRA UV4_F16: 4 vertices * 16 bytes (8 f16 channels per vertex; ch0=u, ch1=v)
		local vextra: [64]u8
		_p = smem.zero(&vextra[0], 64)
		local h0: u16 = half.f32_to_f16_bits(0x00000000) // 0.0
		local h1: u16 = half.f32_to_f16_bits(0x3F800000) // 1.0
		_put16(&vextra[0], 0, h0);  _put16(&vextra[0], 2, h0)
		_put16(&vextra[0], 16, h1); _put16(&vextra[0], 18, h0)
		_put16(&vextra[0], 32, h1); _put16(&vextra[0], 34, h1)
		_put16(&vextra[0], 48, h0); _put16(&vextra[0], 50, h1)

		local secs: [3]model.BuildSection
		_p = smem.zero((&secs[0]) as *u8, sizeof(model.BuildSection) * 3)
		secs[0].kind = model.SEC_VCHUNKS
		secs[0].data = (&chunk) as *const u8
		secs[0].byte_len = sizeof(model.VertexChunk) as u64
		secs[0].elem_count = 1
		secs[0].elem_stride = sizeof(model.VertexChunk) as u32

		secs[1].kind = model.SEC_VPOS
		secs[1].data = (&vpos[0]) as *const u8
		secs[1].byte_len = (sizeof(model.Vpos) * 4) as u64
		secs[1].elem_count = 4
		secs[1].elem_stride = sizeof(model.Vpos) as u32

		secs[2].kind = model.SEC_VEXTRA
		secs[2].flags = model.SEC_F_VEXTRA_UV4_F16
		secs[2].data = &vextra[0]
		secs[2].byte_len = 64
		secs[2].elem_count = 4
		secs[2].elem_stride = 16

		local model_len, mrc = model.build(&opts, &secs[0], 3, &b.model_out[0], 4096)
		if mrc ~= model.OK or model_len == 0 then return 5 end
		if _write_file(paths.model_path, &b.model_out[0], model_len) ~= 0 then return 6 end

		// Build 2-chunk quad with distinct chunk origins decoding to the exact same world positions
		local opts2: model.BuildOpts = opts
		opts2.vchunk_count = 2
		local chunks2: [2]model.VertexChunk
		_p = smem.zero((&chunks2[0]) as *u8, sizeof(model.VertexChunk) * 2)
		chunks2[0].base_i32[0] = -3
		chunks2[0].base_i32[1] = -3
		chunks2[0].base_i32[2] = 0
		chunks2[0].first_vertex = 0
		chunks2[0].vertex_count = 2
		chunks2[1].base_i32[0] = -10
		chunks2[1].base_i32[1] = 1
		chunks2[1].base_i32[2] = 0
		chunks2[1].first_vertex = 2
		chunks2[1].vertex_count = 2

		local vpos2: [4]model.Vpos
		_p = smem.zero((&vpos2[0]) as *u8, sizeof(model.Vpos) * 4)
		if model.encode_vpos(-3, -3, 2, &chunks2[0], 0, &vpos2[0]) ~= model.OK then return 9 end
		if model.encode_vpos( 3, -3, 2, &chunks2[0], 0, &vpos2[1]) ~= model.OK then return 10 end
		if model.encode_vpos( 3,  3, 2, &chunks2[1], 0, &vpos2[2]) ~= model.OK then return 11 end
		if model.encode_vpos(-3,  3, 2, &chunks2[1], 0, &vpos2[3]) ~= model.OK then return 12 end

		secs[0].data = (&chunks2[0]) as *const u8
		secs[0].byte_len = (sizeof(model.VertexChunk) * 2) as u64
		secs[0].elem_count = 2
		secs[1].data = (&vpos2[0]) as *const u8
		local model_len2, mrc2 = model.build(&opts2, &secs[0], 3, &b.model_out[0], 4096)
		if mrc2 ~= model.OK or model_len2 == 0 then return 13 end
		if _write_file(paths.model_2chunk_path, &b.model_out[0], model_len2) ~= 0 then return 14 end

		// Build horizontally UV-flipped quad (u: 0 <-> 1) to verify UV changes alter rendered pixels
		local vextra_flip: [64]u8
		_p = smem.zero(&vextra_flip[0], 64)
		_put16(&vextra_flip[0], 0, h1);  _put16(&vextra_flip[0], 2, h0)
		_put16(&vextra_flip[0], 16, h0); _put16(&vextra_flip[0], 18, h0)
		_put16(&vextra_flip[0], 32, h0); _put16(&vextra_flip[0], 34, h1)
		_put16(&vextra_flip[0], 48, h1); _put16(&vextra_flip[0], 50, h1)

		secs[0].data = (&chunk) as *const u8
		secs[0].byte_len = sizeof(model.VertexChunk) as u64
		secs[0].elem_count = 1
		secs[1].data = (&vpos[0]) as *const u8
		secs[2].data = &vextra_flip[0]
		local model_len3, mrc3 = model.build(&opts, &secs[0], 3, &b.model_out[0], 4096)
		if mrc3 ~= model.OK or model_len3 == 0 then return 15 end
		if _write_file(paths.model_uv_path, &b.model_out[0], model_len3) ~= 0 then return 16 end

		// Build 4x4 RGBA8 checkerboard .texture (TEX1, page_shift=12)
		local rgba: [64]u8
		for y in 0 ..< (4 as usize) do
			for x in 0 ..< (4 as usize) do
				local off: usize = (y * 4 + x) * 4
				if ((x + y) & 1) == 0 then
					rgba[off + 0] = 240
					rgba[off + 1] = 180
					rgba[off + 2] = 60
					rgba[off + 3] = 255
				else
					rgba[off + 0] = 40
					rgba[off + 1] = 210
					rgba[off + 2] = 230
					rgba[off + 3] = 255
				end
			end
		end

		local topts: texture.EncodeOpts
		_p = smem.zero((&topts) as *u8, sizeof(texture.EncodeOpts))
		topts.pixel_format = texture.FMT_RGBA8
		topts.dimension = texture.DIM_2D
		topts.color_space = texture.CS_LINEAR
		topts.mip_count = 1
		topts.tail_mip_count = 1
		topts.wrap_u = texture.WRAP_CLAMP_EDGE
		topts.wrap_v = texture.WRAP_CLAMP_EDGE
		topts.wrap_w = texture.WRAP_CLAMP_EDGE
		topts.max_aniso = 1
		topts.page_shift = texture.PAGE_SHIFT_MIN
		topts.width = 4
		topts.height = 4
		topts.depth_or_layers = 1

		local mip: texture.MipInput
		_p = smem.zero((&mip) as *u8, sizeof(texture.MipInput))
		mip.data = &rgba[0]
		mip.len = 64
		mip.compression = texture.COMP_NONE

		local tex_len: usize = 0
		local req: texture.EncodeReq = {
			opts = &topts,
			mips = &mip,
			dst = &b.tex_out[0],
			dst_cap = 8192,
			b3_scratch = &b.b3_scratch[0],
			comp_scratch = nil,
			comp_cap = 0,
			out_bytes = &tex_len
		}
		if texture.encode(&req) ~= texture.OK or tex_len == 0 then return 7 end
		if _write_file(paths.tex_path, &b.tex_out[0], tex_len) ~= 0 then return 8 end

		// Build ZSTD-compressed .texture to test undersized decode scratch rejection
		mip.compression = texture.COMP_ZSTD
		tex_len = 0
		local req_zstd: texture.EncodeReq = {
			opts = &topts,
			mips = &mip,
			dst = &b.tex_out[0],
			dst_cap = 8192,
			b3_scratch = &b.b3_scratch[0],
			comp_scratch = &b.zstd_enc[0],
			comp_cap = texture.ZSTD_ENC_SCRATCH_BYTES,
			out_bytes = &tex_len
		}
		if texture.encode(&req_zstd) ~= texture.OK or tex_len == 0 then return 17 end
		if _write_file(paths.tex_zstd_path, &b.tex_out[0], tex_len) ~= 0 then return 18 end
		return 0
	end
end
EOF

cat > "$TMP/gen_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/os/fs.asm" as osfs
import "std/mem.hydro" as smem
import "std/math/f16.hydro" as half
import "std/hash/crc32c.hydro" as crc32c
import "std/hash/xxhash.hydro" as xxhash
import "std/crypto/blake3.hydro" as blake3
import "std/scene/mex_mat.hydro" as mmat
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/scene/model.hydro" as model
import "std/scene/texture.hydro" as texture
import "$TMP/gen_assets.hydro" as gen

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		addr.near @a0, bufs
		addr.near @a1, paths
		invoke gen.generate
		a0 := r0
		invoke proc.exit
	end
emit_once proc.text
emit_once osfs.text
emit_once smem.text
emit_once half.text
emit_once crc32c.text
emit_once crc32c.rodata
emit_once xxhash.text
emit_once xxhash.rodata
emit_once blake3.text
emit_once mmat.text
emit_once lz4.text
emit_once zstd.text
emit_once crph.text
emit_once model.text
emit_once texture.text
emit_once gen.text
align 8
paths:
	qword path_model
	qword path_model_2chunk
	qword path_model_uv
	qword path_tex
	qword path_tex_zstd
path_model: byte "$TMP/quad.model", 0
path_model_2chunk: byte "$TMP/quad_2chunk.model", 0
path_model_uv: byte "$TMP/quad_uv_flip.model", 0
path_tex: byte "$TMP/checker.texture", 0
path_tex_zstd: byte "$TMP/checker_zstd.texture", 0
text_end:
align 4096
region bss, nobits
	align 64
	bufs: reserve gen.GenBufs
end
emit bss
bss_end:
EOF
HOST_ABI=sysv_x64
if [ "$HOST_ARCH" = aarch64 ]; then HOST_ABI=aapcs64; fi
"$SAP" build --target "$HOST_ABI" "$TMP/gen_host.asm" -o "$TMP/gen_assets"
chmod +x "$TMP/gen_assets"
"$TMP/gen_assets"
test -s "$TMP/quad.model"
test -s "$TMP/quad_2chunk.model"
test -s "$TMP/quad_uv_flip.model"
test -s "$TMP/checker.texture"
test -s "$TMP/checker_zstd.texture"
cp "$TMP/quad.model" "$TMP/quad.mex"
cp "$TMP/quad.model" "$TMP/quad.mexb"
cp "$TMP/checker.texture" "$TMP/checker.tex"
echo "PASS: generated valid .model/.mex/.mexb (1-chunk, 2-chunk, flipped-UV), .texture/.tex (uncompressed + ZSTD), .shot/.lsht (base + tinted)"

# 5. Phase A: Pure L1 asset extension dispatch, load parity, and malformed header/version rejection (sysv_x64 + aapcs64)
cat > "$TMP/parity.hydro" <<'EOF'
module_version 1, 0, 0
import "std/mem.hydro" as smem
import "std/scene/model.hydro" as model
import "std/scene/texture.hydro" as texture
import "std/scene/shot.hydro" as shot
import "std/scene/mex.hydro" as mex
import "std/image/tex.hydro" as tex
import "std/scene/snapshot.hydro" as snapshot

export struct ParityState
	scratch: [4096]u8
	corrupt: [8192]u8
	mip_a: [64]u8
	mip_b: [64]u8
	uv_a: [32]f32
	uv_b: [32]f32
end

export struct ParityArgs
	model_new: *const u8
	model_new_len: usize
	model_old: *const u8
	model_old_len: usize
	model_mexb: *const u8
	model_mexb_len: usize
	tex_new: *const u8
	tex_new_len: usize
	tex_old: *const u8
	tex_old_len: usize
	tex_zstd: *const u8
	tex_zstd_len: usize
	shot_new: *const u8
	shot_new_len: usize
	shot_old: *const u8
	shot_old_len: usize
end

region text
	function _check_extensions(): i32
		if not model.has_extension("hero.model", 10) then return 1 end
		if not model.has_extension("assets/HERO.MODEL", 17) then return 2 end
		if not model.has_extension("hero.mex", 8) then return 3 end
		if not model.has_extension("hero.mexb", 9) then return 4 end
		if model.has_extension(".model", 6) then return 5 end
		if model.has_extension("dir/.mex", 8) then return 6 end
		if model.has_extension("hero.obj", 8) then return 7 end
		if model.has_extension(nil, 10) then return 8 end

		if not texture.has_extension("albedo.texture", 14) then return 10 end
		if not texture.has_extension("dir/ALBEDO.TEXTURE", 18) then return 11 end
		if not texture.has_extension("albedo.tex", 10) then return 12 end
		if not texture.has_extension("albedo.TEX", 10) then return 13 end
		if texture.has_extension(".texture", 8) then return 14 end
		if texture.has_extension("albedo.png", 10) then return 15 end

		if not shot.has_extension("studio.shot", 11) then return 20 end
		if not shot.has_extension("scenes/STUDIO.SHOT", 18) then return 21 end
		if not shot.has_extension("studio.lsht", 11) then return 22 end
		if not shot.has_extension("studio.LSHT", 11) then return 23 end
		if shot.has_extension(".shot", 5) then return 24 end
		if shot.has_extension("studio.json", 11) then return 25 end
		return 0
	end

	export function run(st: *ParityState, a: *const ParityArgs): i32
		local ext_rc: i32 = _check_extensions()
		if ext_rc ~= 0 then return ext_rc end

		// .model vs .mex vs .mexb parity + VEXTRA UV4_F16 unpack parity
		if model.validate(a.model_new, a.model_new_len, &st.scratch[0], 4096) ~= model.OK then return 30 end
		if mex.mex_validate_mexb(a.model_old, a.model_old_len, &st.scratch[0], 4096) ~= mex.MEX_OK then return 31 end
		if model.validate(a.model_mexb, a.model_mexb_len, &st.scratch[0], 4096) ~= model.OK then return 29 end
		if mex.mex_validate_mexb(a.model_mexb, a.model_mexb_len, &st.scratch[0], 4096) ~= mex.MEX_OK then return 28 end
		local v_new: model.VextraView
		local v_old: mex.VextraView
		if model.vextra_view(a.model_new, a.model_new_len, &v_new) ~= model.OK then return 32 end
		if mex.mex_vextra_view(a.model_old, a.model_old_len, &v_old) ~= mex.MEX_OK then return 33 end
		if v_new.vertex_count ~= v_old.vertex_count or v_new.stride ~= v_old.stride or v_new.uv4_encoding ~= v_old.uv4_encoding then return 34 end
		if model.vextra_unpack_uv4(&v_new, &st.uv_a[0], 32) ~= model.OK then return 35 end
		if mex.mex_vextra_unpack_uv4(&v_old, &st.uv_b[0], 32) ~= mex.MEX_OK then return 36 end
		if not smem.eq((&st.uv_a[0]) as *const u8, (&st.uv_b[0]) as *const u8, 32 * 4) then return 37 end

		// Malformed magic, unsupported version, and payload-only corruption rejected identically under .model and .mex
		local _p = smem.copy(&st.corrupt[0], a.model_new, a.model_new_len)
		st.corrupt[0] = 0x58
		if model.validate(&st.corrupt[0], a.model_new_len, &st.scratch[0], 4096) == model.OK then return 38 end
		if mex.mex_validate_mexb(&st.corrupt[0], a.model_new_len, &st.scratch[0], 4096) == mex.MEX_OK then return 39 end
		_p = smem.copy(&st.corrupt[0], a.model_new, a.model_new_len)
		st.corrupt[4] = 99
		if model.validate(&st.corrupt[0], a.model_new_len, &st.scratch[0], 4096) == model.OK then return 40 end
		if mex.mex_validate_mexb(&st.corrupt[0], a.model_new_len, &st.scratch[0], 4096) == mex.MEX_OK then return 41 end
		_p = smem.copy(&st.corrupt[0], a.model_new, a.model_new_len)
		st.corrupt[a.model_new_len - 1] = st.corrupt[a.model_new_len - 1] ^ 0x01
		if model.validate(&st.corrupt[0], a.model_new_len, &st.scratch[0], 4096) ~= model.ERR_CORRUPT then return 70 end
		if mex.mex_validate_mexb(&st.corrupt[0], a.model_new_len, &st.scratch[0], 4096) ~= mex.MEX_ERR_CORRUPT then return 71 end

		// .texture vs .tex parity
		if texture.validate(a.tex_new, a.tex_new_len, &st.scratch[0]) ~= texture.OK then return 42 end
		if tex.validate(a.tex_old, a.tex_old_len, &st.scratch[0]) ~= tex.OK then return 43 end
		local th_new: texture.Header
		local th_old: tex.TexHeader
		if texture.open_header(a.tex_new, a.tex_new_len, &th_new) ~= texture.OK then return 44 end
		if tex.open_header(a.tex_old, a.tex_old_len, &th_old) ~= tex.OK then return 45 end
		if not smem.eq((&th_new) as *const u8, (&th_old) as *const u8, sizeof(texture.Header)) then return 46 end
		local md_new: texture.MipDesc
		local md_old: tex.TexMipDesc
		if texture.get_mip_desc(a.tex_new, a.tex_new_len, &th_new, 0, &md_new) ~= texture.OK then return 47 end
		if tex.get_mip_desc(a.tex_old, a.tex_old_len, &th_old, 0, &md_old) ~= tex.OK then return 48 end
		local dreq_new: texture.DecodeMipReq = {
			buf = a.tex_new,
			len = a.tex_new_len,
			desc = &md_new,
			dst = &st.mip_a[0],
			dst_cap = 64,
			scratch = &st.scratch[0],
			scratch_cap = 4096
		}
		if texture.decode_mip_ex(&dreq_new) ~= texture.OK then return 49 end
		if tex.decode_mip(a.tex_old, a.tex_old_len, &md_old, &st.mip_b[0], 64, &st.scratch[0]) ~= tex.OK then return 50 end
		if not smem.eq(&st.mip_a[0], &st.mip_b[0], 64) then return 51 end

		// Compressed-mip / undersized-scratch check via decode_mip_ex
		if texture.validate(a.tex_zstd, a.tex_zstd_len, &st.scratch[0]) ~= texture.OK then return 72 end
		local th_z: texture.Header
		local md_z: texture.MipDesc
		if texture.open_header(a.tex_zstd, a.tex_zstd_len, &th_z) ~= texture.OK then return 73 end
		if texture.get_mip_desc(a.tex_zstd, a.tex_zstd_len, &th_z, 0, &md_z) ~= texture.OK then return 74 end
		if md_z.compression ~= texture.COMP_ZSTD then return 75 end
		local dreq_z: texture.DecodeMipReq = {
			buf = a.tex_zstd,
			len = a.tex_zstd_len,
			desc = &md_z,
			dst = &st.mip_a[0],
			dst_cap = 64,
			scratch = &st.scratch[0],
			scratch_cap = 4096
		}
		if texture.decode_mip_ex(&dreq_z) ~= texture.ERR_NOSPC then return 76 end

		// Malformed magic, unsupported version, and payload-only corruption rejected identically under .texture and .tex
		_p = smem.copy(&st.corrupt[0], a.tex_new, a.tex_new_len)
		st.corrupt[0] = 0x00
		if texture.validate(&st.corrupt[0], a.tex_new_len, &st.scratch[0]) == texture.OK then return 52 end
		if tex.validate(&st.corrupt[0], a.tex_new_len, &st.scratch[0]) == tex.OK then return 53 end
		_p = smem.copy(&st.corrupt[0], a.tex_new, a.tex_new_len)
		st.corrupt[4] = 9
		if texture.validate(&st.corrupt[0], a.tex_new_len, &st.scratch[0]) == texture.OK then return 54 end
		if tex.validate(&st.corrupt[0], a.tex_new_len, &st.scratch[0]) == tex.OK then return 55 end
		_p = smem.copy(&st.corrupt[0], a.tex_new, a.tex_new_len)
		st.corrupt[a.tex_new_len - 1] = st.corrupt[a.tex_new_len - 1] ^ 0x01
		local th_c: texture.Header
		local md_c: texture.MipDesc
		if texture.open_header(&st.corrupt[0], a.tex_new_len, &th_c) ~= texture.OK then return 77 end
		if texture.validate(&st.corrupt[0], a.tex_new_len, &st.scratch[0]) ~= texture.ERR_CORRUPT then return 78 end
		if tex.validate(&st.corrupt[0], a.tex_new_len, &st.scratch[0]) ~= tex.ERR_CORRUPT then return 79 end
		if texture.get_mip_desc(&st.corrupt[0], a.tex_new_len, &th_c, 0, &md_c) ~= texture.OK then return 80 end
		local dreq_c: texture.DecodeMipReq = {
			buf = &st.corrupt[0],
			len = a.tex_new_len,
			desc = &md_c,
			dst = &st.mip_a[0],
			dst_cap = 64,
			scratch = &st.scratch[0],
			scratch_cap = 4096
		}
		if texture.decode_mip_ex(&dreq_c) ~= texture.ERR_CORRUPT then return 81 end

		// .shot vs .lsht parity
		local sh_new: shot.Shot
		local sh_old: snapshot.Snapshot
		_p = smem.zero((&sh_new) as *u8, sizeof(shot.Shot))
		_p = smem.zero((&sh_old) as *u8, sizeof(snapshot.Snapshot))
		if shot.decode(a.shot_new, a.shot_new_len, &sh_new) ~= shot.OK then return 60 end
		if snapshot.decode(a.shot_old, a.shot_old_len, &sh_old) ~= snapshot.OK then return 61 end
		if not smem.eq((&sh_new) as *const u8, (&sh_old) as *const u8, sizeof(shot.Shot)) then return 62 end

		// Malformed magic and unsupported version rejected identically under .shot and .lsht
		_p = smem.copy(&st.corrupt[0], a.shot_new, a.shot_new_len)
		st.corrupt[0] = 0x00
		if shot.decode(&st.corrupt[0], a.shot_new_len, &sh_new) ~= shot.ERR_VERSION then return 63 end
		if snapshot.decode(&st.corrupt[0], a.shot_new_len, &sh_old) ~= snapshot.ERR_VERSION then return 64 end
		_p = smem.copy(&st.corrupt[0], a.shot_new, a.shot_new_len)
		st.corrupt[4] = 7
		if shot.decode(&st.corrupt[0], a.shot_new_len, &sh_new) ~= shot.ERR_VERSION then return 65 end
		if snapshot.decode(&st.corrupt[0], a.shot_new_len, &sh_old) ~= snapshot.ERR_VERSION then return 66 end
		return 0
	end
end
EOF

cat > "$TMP/parity_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/mem.hydro" as smem
import "std/math/f16.hydro" as half
import "std/hash/crc32c.hydro" as crc32c
import "std/hash/xxhash.hydro" as xxhash
import "std/crypto/blake3.hydro" as blake3
import "std/scene/mex_mat.hydro" as mmat
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/scene/model.hydro" as model
import "std/scene/texture.hydro" as texture
import "std/scene/shot.hydro" as shot
import "std/scene/mex.hydro" as mex
import "std/image/tex.hydro" as tex
import "$TMP/parity.hydro" as parity

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		addr.near @a0, state
		addr.near @a1, args
		invoke parity.run
		a0 := r0
		invoke proc.exit
	end

emit_once proc.text
emit_once smem.text
emit_once half.text
emit_once crc32c.text
emit_once crc32c.rodata
emit_once xxhash.text
emit_once xxhash.rodata
emit_once blake3.text
emit_once mmat.text
emit_once lz4.text
emit_once zstd.text
emit_once crph.text
emit_once model.text
emit_once texture.text
emit_once shot.text
emit_once mex.text
emit_once tex.text
emit_once parity.text
emit_once parity.rodata

align 8
args:
	qword asset_model_new, asset_model_new_end - asset_model_new
	qword asset_model_old, asset_model_old_end - asset_model_old
	qword asset_model_mexb, asset_model_mexb_end - asset_model_mexb
	qword asset_tex_new, asset_tex_new_end - asset_tex_new
	qword asset_tex_old, asset_tex_old_end - asset_tex_old
	qword asset_tex_zstd, asset_tex_zstd_end - asset_tex_zstd
	qword asset_shot_new, asset_shot_new_end - asset_shot_new
	qword asset_shot_old, asset_shot_old_end - asset_shot_old

align 16
asset_model_new: incbin "$TMP/quad.model"
asset_model_new_end:
align 16
asset_model_old: incbin "$TMP/quad.mex"
asset_model_old_end:
align 16
asset_model_mexb: incbin "$TMP/quad.mexb"
asset_model_mexb_end:
align 16
asset_tex_new: incbin "$TMP/checker.texture"
asset_tex_new_end:
align 16
asset_tex_old: incbin "$TMP/checker.tex"
asset_tex_old_end:
align 16
asset_tex_zstd: incbin "$TMP/checker_zstd.texture"
asset_tex_zstd_end:
align 16
asset_shot_new: incbin "$TMP/studio.shot"
asset_shot_new_end:
align 16
asset_shot_old: incbin "$TMP/studio.lsht"
asset_shot_old_end:

text_end:
align 4096
region bss, nobits
	align 64
	state: reserve parity.ParityState
end
emit bss
bss_end:
EOF

for abi in sysv_x64 aapcs64; do
	"$SAP" build --target "$abi" "$TMP/parity_host.asm" -o "$TMP/parity_$abi"
	chmod +x "$TMP/parity_$abi"
	if [ "$abi" = sysv_x64 ]; then run_x64 "$TMP/parity_$abi"; else run_a64 "$TMP/parity_$abi"; fi
	echo "PASS: $abi asset extension dispatch, load parity & malformed-header rejection"
done

# 6. Phase B: Rendered example qualifying #354 + #355 + #356 + #357 via Bifrost CPU
cat > "$TMP/render_driver.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "examples/scene/descriptive_scene.hydro" as scene

export struct RenderHarnessState
	scene_st: scene.SceneState
end

export struct RenderHarnessArgs
	model_new: *const u8
	model_new_len: usize
	model_old: *const u8
	model_old_len: usize
	model_mexb: *const u8
	model_mexb_len: usize
	model_2chunk: *const u8
	model_2chunk_len: usize
	model_uv: *const u8
	model_uv_len: usize
	tex_new: *const u8
	tex_new_len: usize
	tex_old: *const u8
	tex_old_len: usize
	tex_zstd: *const u8
	tex_zstd_len: usize
	shot_new: *const u8
	shot_new_len: usize
	shot_old: *const u8
	shot_old_len: usize
	shot_tinted: *const u8
	shot_tinted_len: usize
	shaders: *const bt.Program
	ops: *const bt.DriverOps
end

region text
	function _close(a: u32, b: u32, tol: u32): bool
		if a >= b then return (a - b) <= tol end
		return (b - a) <= tol
	end

	function _is_bgra(px: u32, r: u32, g: u32, b: u32, tol: u32): bool
		local pb: u32 = px & 0xFF
		local pg: u32 = (px >> 8) & 0xFF
		local pr: u32 = (px >> 16) & 0xFF
		local pa: u32 = (px >> 24) & 0xFF
		return pa == 255 and _close(pr, r, tol) and _close(pg, g, tol) and _close(pb, b, tol)
	end

	export function run(st: *RenderHarnessState, a: *const RenderHarnessArgs): i32
		local desc_new: scene.RenderDesc = {
			model_bytes = a.model_new,
			model_len = a.model_new_len,
			tex_bytes = a.tex_new,
			tex_len = a.tex_new_len,
			shot_bytes = a.shot_new,
			shot_len = a.shot_new_len,
			shaders = a.shaders,
			ops = a.ops
		}
		local res_new: scene.SceneResult
		local rc_new: i32 = scene.render(&st.scene_st, &desc_new, &res_new)
		if rc_new ~= 0 then return 100 + rc_new end

		// Render oracle: sky clear color + adjacent checkerboard texel sample colors
		if not _is_bgra(res_new.corner_pixel, 26, 51, 77, 2) then return 70 end
		local sample_a: u32 = st.scene_st.pixels[14 * 64 + 14]
		local sample_b: u32 = st.scene_st.pixels[14 * 64 + 26]
		local a_is_even: bool = _is_bgra(sample_a, 240, 180, 60, 2)
		local a_is_odd: bool = _is_bgra(sample_a, 40, 210, 230, 2)
		if a_is_even then
			if not _is_bgra(sample_b, 40, 210, 230, 2) then return 71 end
		elseif a_is_odd then
			if not _is_bgra(sample_b, 240, 180, 60, 2) then return 72 end
		else
			return 73
		end

		// Legacy .mex + .tex + .lsht parity
		local desc_old: scene.RenderDesc = {
			model_bytes = a.model_old,
			model_len = a.model_old_len,
			tex_bytes = a.tex_old,
			tex_len = a.tex_old_len,
			shot_bytes = a.shot_old,
			shot_len = a.shot_old_len,
			shaders = a.shaders,
			ops = a.ops
		}
		local res_old: scene.SceneResult
		local rc_old: i32 = scene.render(&st.scene_st, &desc_old, &res_old)
		if rc_old ~= 0 then return 150 + rc_old end

		if res_new.pixel_crc32c == 0 or res_new.lit_pixels < 1000 then return 90 end
		if res_new.pixel_crc32c ~= res_old.pixel_crc32c then return 91 end
		if res_new.corner_pixel ~= res_old.corner_pixel then return 92 end
		if res_new.center_pixel ~= res_old.center_pixel then return 93 end
		if res_new.lit_pixels ~= res_old.lit_pixels then return 94 end

		// Legacy .mexb parity
		local desc_mexb: scene.RenderDesc = desc_new
		desc_mexb.model_bytes = a.model_mexb
		desc_mexb.model_len = a.model_mexb_len
		local res_mexb: scene.SceneResult
		if scene.render(&st.scene_st, &desc_mexb, &res_mexb) ~= 0 then return 74 end
		if res_mexb.pixel_crc32c ~= res_new.pixel_crc32c or res_mexb.lit_pixels ~= res_new.lit_pixels then return 75 end

		// Two-chunk model regression: must decode identically to single-chunk quad
		local desc_2c: scene.RenderDesc = desc_new
		desc_2c.model_bytes = a.model_2chunk
		desc_2c.model_len = a.model_2chunk_len
		local res_2c: scene.SceneResult
		if scene.render(&st.scene_st, &desc_2c, &res_2c) ~= 0 then return 76 end
		if res_2c.pixel_crc32c ~= res_new.pixel_crc32c or res_2c.center_pixel ~= res_new.center_pixel or res_2c.lit_pixels ~= res_new.lit_pixels then return 77 end

		// UV-flipped model: must swap checkerboard color at sample_a while keeping sky & quad silhouette
		local desc_uv: scene.RenderDesc = desc_new
		desc_uv.model_bytes = a.model_uv
		desc_uv.model_len = a.model_uv_len
		local res_uv: scene.SceneResult
		if scene.render(&st.scene_st, &desc_uv, &res_uv) ~= 0 then return 78 end
		if res_uv.pixel_crc32c == res_new.pixel_crc32c then return 79 end
		if res_uv.corner_pixel ~= res_new.corner_pixel or res_uv.lit_pixels ~= res_new.lit_pixels then return 80 end
		local uv_sample_a: u32 = st.scene_st.pixels[14 * 64 + 14]
		if a_is_even then
			if not _is_bgra(uv_sample_a, 40, 210, 230, 2) then return 81 end
		else
			if not _is_bgra(uv_sample_a, 240, 180, 60, 2) then return 82 end
		end

		// Tinted shot (ambient = (0.5, 0.25, 0.5) * 1.0): must scale RGB at sample_a while keeping sky
		local desc_tint: scene.RenderDesc = desc_new
		desc_tint.shot_bytes = a.shot_tinted
		desc_tint.shot_len = a.shot_tinted_len
		local res_tint: scene.SceneResult
		if scene.render(&st.scene_st, &desc_tint, &res_tint) ~= 0 then return 83 end
		if res_tint.pixel_crc32c == res_new.pixel_crc32c then return 84 end
		if res_tint.corner_pixel ~= res_new.corner_pixel or res_tint.lit_pixels ~= res_new.lit_pixels then return 85 end
		local tint_sample_a: u32 = st.scene_st.pixels[14 * 64 + 14]
		if a_is_even then
			if not _is_bgra(tint_sample_a, 120, 45, 30, 2) then return 86 end
		else
			if not _is_bgra(tint_sample_a, 20, 52, 115, 2) then return 87 end
		end

		// ZSTD-compressed texture with 4096-byte scratch: must cleanly reject (rc == 35) without OOB
		local desc_zstd: scene.RenderDesc = desc_new
		desc_zstd.tex_bytes = a.tex_zstd
		desc_zstd.tex_len = a.tex_zstd_len
		local res_zstd: scene.SceneResult
		if scene.render(&st.scene_st, &desc_zstd, &res_zstd) ~= 35 then return 88 end
		return 0
	end
end
EOF

run_render_target() {
	local tgt=$1 isa=$2 abi=$3 runner=$4 kind=$5
	cat > "$TMP/host_$tgt.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/mem.hydro" as smem
import "std/math/f16.hydro" as half
import "std/hash/crc32c.hydro" as crc32c
import "std/hash/xxhash.hydro" as xxhash
import "std/crypto/blake3.hydro" as blake3
import "std/scene/mex_mat.hydro" as mmat
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/bifrost/types.asm" as bt
import "std/bifrost/auto.asm" as auto
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/drivers/cpu.asm" as driver
import "std/scene/model.hydro" as model
import "std/scene/texture.hydro" as texture
import "std/scene/shot.hydro" as shot
import "examples/scene/descriptive_scene.hydro" as scene
import "examples/scene/descriptive_scene_shaders.hydro" as shaders
import "$TMP/render_driver.hydro" as rdrv

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		addr.near @a0, ops
		invoke driver.get_ops
		addr.near @a0, state
		addr.near @a1, args
		invoke rdrv.run
		a0 := r0
		invoke proc.exit
	end

emit_once proc.text
emit_once smem.text
emit_once half.text
emit_once crc32c.text
emit_once crc32c.rodata
emit_once xxhash.text
emit_once xxhash.rodata
emit_once blake3.text
emit_once mmat.text
emit_once lz4.text
emit_once zstd.text
emit_once crph.text
emit_once auto.core
emit_once bf.swapchain
emit_once model.text
emit_once texture.text
emit_once shot.text
emit_once scene.text
emit_once rdrv.text

align 32
code_vs: emit shaders.scene_vs as $tgt
align 32
code_fs: emit shaders.scene_fs as $tgt

align 8
programs:
	dword bt.PROG_$kind, bt.ISA_$isa
	qword code_vs, code_vs.SIZE
	dword code_vs.INSTRLEN, code_vs.FULLREGS, code_vs.CONSTVEC4S, 0, 0, 0, 0, 0, 0, code_vs.NUM_BUFS
	dword bt.PROG_$kind, bt.ISA_$isa
	qword code_fs, code_fs.SIZE
	dword code_fs.INSTRLEN, code_fs.FULLREGS, code_fs.CONSTVEC4S, 0, 0, 0, 0, 0, 0, code_fs.NUM_BUFS
assert $ - programs == 2 * bt.Program.SIZE

align 8
args:
	qword asset_model_new, asset_model_new_end - asset_model_new
	qword asset_model_old, asset_model_old_end - asset_model_old
	qword asset_model_mexb, asset_model_mexb_end - asset_model_mexb
	qword asset_model_2chunk, asset_model_2chunk_end - asset_model_2chunk
	qword asset_model_uv, asset_model_uv_end - asset_model_uv
	qword asset_tex_new, asset_tex_new_end - asset_tex_new
	qword asset_tex_old, asset_tex_old_end - asset_tex_old
	qword asset_tex_zstd, asset_tex_zstd_end - asset_tex_zstd
	qword asset_shot_new, asset_shot_new_end - asset_shot_new
	qword asset_shot_old, asset_shot_old_end - asset_shot_old
	qword asset_shot_tinted, asset_shot_tinted_end - asset_shot_tinted
	qword programs
	qword ops

align 16
asset_model_new: incbin "$TMP/quad.model"
asset_model_new_end:
align 16
asset_model_old: incbin "$TMP/quad.mex"
asset_model_old_end:
align 16
asset_model_mexb: incbin "$TMP/quad.mexb"
asset_model_mexb_end:
align 16
asset_model_2chunk: incbin "$TMP/quad_2chunk.model"
asset_model_2chunk_end:
align 16
asset_model_uv: incbin "$TMP/quad_uv_flip.model"
asset_model_uv_end:
align 16
asset_tex_new: incbin "$TMP/checker.texture"
asset_tex_new_end:
align 16
asset_tex_old: incbin "$TMP/checker.tex"
asset_tex_old_end:
align 16
asset_tex_zstd: incbin "$TMP/checker_zstd.texture"
asset_tex_zstd_end:
align 16
asset_shot_new: incbin "$TMP/studio.shot"
asset_shot_new_end:
align 16
asset_shot_old: incbin "$TMP/studio.lsht"
asset_shot_old_end:
align 16
asset_shot_tinted: incbin "$TMP/studio_tinted.shot"
asset_shot_tinted_end:

text_end:
align 4096
region bss, nobits
	ops: reserve bt.DriverOps
	align 64
	state: reserve rdrv.RenderHarnessState
end
emit bss
bss_end:
EOF
	"$SAP" build --target "$abi" "$TMP/host_$tgt.asm" -o "$TMP/run_$tgt"
	chmod +x "$TMP/run_$tgt"
	"$runner" "$TMP/run_$tgt" || { echo "FAIL: $tgt ($abi) exited with status $?"; exit 1; }
	echo "PASS: $tgt ($abi) rendered descriptive scene example (#354+#355+#356+#357)"
}

run_render_target shader_ir SHADER_IR sysv_x64 run_x64 SHADER_IR
run_render_target cpu_x64_sse2 CPU_SSE2 sysv_x64 run_x64 NATIVE
if [[ $HOST_ARCH == aarch64 || -n ${A64_QEMU:-} ]]; then
	run_render_target cpu_a64_neon CPU_NEON aapcs64 run_a64 NATIVE
fi
