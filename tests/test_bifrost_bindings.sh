#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source tests/test_common.sh
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 0-byte import check for Milestone 3 module
printf 'import "std/bifrost/program_bindings.asm" as mod\n' > "$TMP/imp.asm"
"$SAP" build -t sysv_x64 "$TMP/imp.asm" -o "$TMP/imp.bin"
test ! -s "$TMP/imp.bin"

# ── Shared Hydro shaders: 4-buffer + 1 writable image compute + sampling FS ──
cat > "$TMP/shaders.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt

export shader compute mix4_img, local=(4, 4, 1)
	uniform width: u32 @ 0
	uniform height: u32 @ 1
	buffer readonly a: [u32] @ 0
	buffer readonly b: [u32] @ 1
	buffer readonly c: [u32] @ 2
	buffer readonly d: [u32] @ 3
	texture out_img: texture2d @ 0

	local x: u32 = global_id.x
	local y: u32 = global_id.y
	if x < width then
		if y < height then
			local idx: u32 = y * width + x
			local packed: u32 = a[idx] + b[idx] + c[idx] + d[idx]
			image_store(out_img, x, y, packed)
		end
	end
end

export shader compute sum6_img, local=(4, 4, 1)
	uniform width: u32 @ 0
	uniform height: u32 @ 1
	buffer readonly b0: [u32] @ 0
	buffer readonly b1: [u32] @ 1
	buffer readonly b2: [u32] @ 2
	buffer readonly b3: [u32] @ 3
	buffer readonly b4: [u32] @ 4
	buffer readonly b5: [u32] @ 5
	texture out_img: texture2d @ 0

	local x: u32 = global_id.x
	local y: u32 = global_id.y
	if x < width then
		if y < height then
			local idx: u32 = y * width + x
			local packed: u32 = b0[idx] + b1[idx] + b2[idx] + b3[idx] + b4[idx] + b5[idx]
			image_store(out_img, x, y, packed)
		end
	end
end

export shader vertex quad_vs
	input pos: f32x4 @ in_pos
	output v_pos: f32x4 @ clip_pos
	output v_uv: f32x4 @ varyings
	v_uv = f32x4(pos.z, pos.w, 0.0, 1.0)
	v_pos = f32x4(pos.x, pos.y, 0.0, 1.0)
end

export shader fragment sample_fs
	texture src: texture2d @ 0
	mrt 0, rgba
	input v_uv: f32x4 @ varyings
	output out_c: f32x4 @ mrt0
	out_c = sample2d(src, v_uv.xy)
end

export shader fragment sample2_fs
	texture t0: texture2d @ 0
	texture t1: texture2d @ 1
	mrt 0, rgba
	input v_uv: f32x4 @ varyings
	output out_c: f32x4 @ mrt0
	local c0: f32x4 = sample2d(t0, v_uv.xy)
	local c1: f32x4 = sample2d(t1, v_uv.xy)
	out_c = c0 + c1
end

const assert(mix4_img.STAGE == 4)
const assert(mix4_img.NUM_BINDINGS == 5)
const assert(mix4_img.NUM_BUFS == 4)
const assert(mix4_img.NUM_TEXS == 1)
const assert(mix4_img.out_img_KIND == 4)
const assert(mix4_img.out_img_ACCESS == 2)
const assert(sum6_img.NUM_BUFS == 6)
const assert(sum6_img.NUM_TEXS == 1)
EOF
"$HYDRO" compile --reproducible "$TMP/shaders.hydro" -o "$TMP/shaders.asm"

# ── Part 1: Offline RDNA2 & RDNA3 native ISA verification ───────────────────
cat > "$TMP/isa_check.asm" <<'EOF'
import "shaders.asm" as sh
import "std/gpu/backend.asm" as gpu
k_mix4: emit sh.mix4_img as gpu.target
assert k_mix4.BUF_CBASE == 1
assert k_mix4.NUM_BUFS == 4
k_sum6: emit sh.sum6_img as gpu.target
assert k_sum6.BUF_CBASE == 1
assert k_sum6.NUM_BUFS == 6
EOF

for gtarget in amd_rdna2 amd_rdna3; do
	"$SAP" build -t sysv_x64 --gpu "$gtarget" -I "$TMP" "$TMP/isa_check.asm" -o "$TMP/isa_${gtarget}.bin"
	python3 - "$TMP/isa_${gtarget}.bin" "$gtarget" <<'PY'
import struct, sys
data = open(sys.argv[1], "rb").read()
target = sys.argv[2]
words = struct.unpack("<%dI" % (len(data) // 4), data)
# Verify prologue s_load_dwordx2/s_load_b64 from s[0:1] into s[68:69], s[70:71], s[72:73], s[74:75]
expected_sload_w0 = [0xf4040000 | ((68 + 2 * b) << 6) for b in range(4)]
for b, w0 in enumerate(expected_sload_w0):
	if w0 not in words:
		raise SystemExit(f"{target}: missing table-mode prologue s_load w0=0x{w0:08x} for buf {b}")
# Verify image_store T# descriptor load from s[2:3] (sbase=1 -> 0xf40c0e01), NOT s[6:7] (0xf40c0e03)
if 0xf40c0e01 not in words:
	raise SystemExit(f"{target}: missing table-mode image_store T# s_load from s[2:3] (0xf40c0e01)")
print(f"[PASS] {target} native ISA verified (BUF_CBASE=1, s[68..75] preload, s[2:3] T# load, {len(words)} dwords)")
PY
done

# ── Part 2: Core contracts + CPU/AMD live 4-buf+image -> sample execution ────
cat > "$TMP/probe.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/static.asm" as bf

export struct Progs
	mix4: bt.Program
	sum6: bt.Program
	quad_vs: bt.Program
	sample_fs: bt.Program
	sample2_fs: bt.Program
end

region text

function run_contract_tests(dev: *bt.Device, caps: *const bt.Caps): i32
	local diag: bt.ValidationDiag = { ..0 }
	local lim: bt.Limits = { ..0 }
	if bf.limits(caps, &lim) ~= bt.OK then return 10 end
	if lim.max_compute_bufs < 8 or lim.max_storage_images < 16 or (lim.binding_caps & bt.BCAP_COMPUTE_TABLE) == 0 then return 11 end

	// 1. Fewer than 4 bindings (2 buffers -> FAST_INLINE)
	local b2: [2]bt.BindingDecl
	b2[0] = { slot = 0, kind = bt.BIND_STORAGE_BUF, access = bt.ACCESS_READ, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	b2[1] = { slot = 1, kind = bt.BIND_STORAGE_BUF, access = bt.ACCESS_WRITE, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	local sig2: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_COMPUTE,
		bindings_ptr = (&b2[0]) as u64, binding_count = 2, ..0
	}
	local lay2: bt.BindingLayout = { ..0 }
	if bf.compile_layout(dev, caps, &sig2, &lay2, &diag) ~= bt.OK or lay2.mode ~= bt.LAYOUT_FAST_INLINE then return 12 end

	// 2. Actual limit (8 compute bufs + 16 storage images = 24 bindings) succeeds
	local b24: [25]bt.BindingDecl
	for i in 0 ..< 8 do
		b24[i] = { slot = i as u32, kind = bt.BIND_STORAGE_BUF, access = bt.ACCESS_READ, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	end
	for i in 0 ..< 16 do
		local slot_i = i as u32
		b24[slot_i + 8] = { slot = slot_i, kind = bt.BIND_STORAGE_IMG, access = bt.ACCESS_WRITE, shape = bt.SHAPE_TEX_2D, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	end
	local sig_lim: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_COMPUTE,
		bindings_ptr = (&b24[0]) as u64, binding_count = 24, required_ops = bt.SHADER_OP_IMAGE_STORE, ..0
	}
	local lay_lim: bt.BindingLayout = { ..0 }
	if bf.compile_layout(dev, caps, &sig_lim, &lay_lim, &diag) ~= bt.OK or lay_lim.mode ~= bt.LAYOUT_TABLE then return 13 end

	// 3. Limit + 1 (9 compute bufs) rejected
	local b9: [9]bt.BindingDecl
	for i in 0 ..< 9 do
		b9[i] = { slot = i as u32, kind = bt.BIND_STORAGE_BUF, access = bt.ACCESS_READ, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	end
	local sig_over: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_COMPUTE,
		bindings_ptr = (&b9[0]) as u64, binding_count = 9, ..0
	}
	local lay_bad: bt.BindingLayout = { ..0 }
	if bf.compile_layout(dev, caps, &sig_over, &lay_bad, &diag) == bt.OK then return 14 end

	// 4. Unsupported target (Intel without BCAP_COMPUTE_TABLE) rejects 5-buf+img table layout
	local intel_caps: bt.Caps = { kind = bt.BACKEND_INTEL, flags = bt.CAP_GFX, ..0 }
	local intel_dev: bt.Device = { kind = bt.BACKEND_INTEL, ..0 }
	if bf.compile_layout(&intel_dev, &intel_caps, &sig_lim, &lay_bad, &diag) ~= bt.ERR_UNSUPPORTED then return 15 end

	// 5. Mismatched stages (conflicting binding kind, conflicting uniform, missing VS output varying)
	local vs_out: [1]bt.StageIO
	vs_out[0] = { location = 0, format = bt.FMT_RGBA32F, components = 4, ..0 }
	local fs_in_bad: [1]bt.StageIO
	fs_in_bad[0] = { location = 1, format = bt.FMT_RGBA32F, components = 4, ..0 }
	local vs_sig: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_VERTEX,
		outputs_ptr = (&vs_out[0]) as u64, output_count = 1, ..0
	}
	local fs_sig_bad: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_FRAGMENT,
		inputs_ptr = (&fs_in_bad[0]) as u64, input_count = 1, ..0
	}
	local merged_b: [4]bt.BindingDecl
	local merged_u: [4]bt.UniformDecl
	local merged_sig: bt.ProgramSignature = { ..0 }
	if bf.merge_signatures(&vs_sig, &fs_sig_bad, &merged_b[0], 4, &merged_u[0], 4, &merged_sig, &diag) == bt.OK or diag.field ~= bt.DIAG_VARYING then return 16 end

	// Conflicting binding kind on same slot
	local cb_vs: [1]bt.BindingDecl
	cb_vs[0] = { slot = 0, kind = bt.BIND_STORAGE_BUF, access = bt.ACCESS_READ, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_VERTEX, ..0 }
	local cb_fs: [1]bt.BindingDecl
	cb_fs[0] = { slot = 0, kind = bt.BIND_UNIFORM_BUF, access = bt.ACCESS_READ, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_FRAGMENT, ..0 }
	local vs_sig2: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_VERTEX,
		bindings_ptr = (&cb_vs[0]) as u64, binding_count = 1, ..0
	}
	local fs_sig2: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_FRAGMENT,
		bindings_ptr = (&cb_fs[0]) as u64, binding_count = 1, ..0
	}
	if bf.merge_signatures(&vs_sig2, &fs_sig2, &merged_b[0], 4, &merged_u[0], 4, &merged_sig, &diag) == bt.OK or diag.field ~= bt.DIAG_BINDING then return 17 end

	return 0
end

export function run_test(kind: u32, dev_index: u32, progs: *const Progs, out_pixels: *u32): i32
	local dev_mem: [131072]u8
	local dev_desc: bt.DeviceDesc = { kind = kind, adapter_index = dev_index, mem = (&dev_mem[0]) as u64, mem_bytes = 131072, ..0 }
	local dev: bt.Device
	if bf.open(&dev, &dev_desc) ~= bt.OK then return 1 end
	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK then bf.close(&dev); return 2 end

	local rc = run_contract_tests(&dev, &caps)
	if rc ~= 0 then bf.close(&dev); return rc end

	// ── A. 4-buffer + 1 writable storage image compute -> sample in fragment shader ──
	local b5: [5]bt.BindingDecl
	for i in 0 ..< 4 do
		b5[i] = { slot = i as u32, kind = bt.BIND_STORAGE_BUF, access = bt.ACCESS_READ, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_COMPUTE, min_bytes = 64, ..0 }
	end
	b5[4] = { slot = 0, kind = bt.BIND_STORAGE_IMG, access = bt.ACCESS_WRITE, shape = bt.SHAPE_TEX_2D, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	local sig5: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_COMPUTE,
		bindings_ptr = (&b5[0]) as u64, binding_count = 5, push_bytes = 8, required_ops = bt.SHADER_OP_IMAGE_STORE, ..0
	}
	local lay5: bt.BindingLayout = { ..0 }
	local diag: bt.ValidationDiag = { ..0 }
	if bf.compile_layout(&dev, &caps, &sig5, &lay5, &diag) ~= bt.OK or lay5.mode ~= bt.LAYOUT_TABLE then return 20 end

	local bufs: [6]bt.Buffer
	local bviews: [6]bt.BufferView
	local bd: bt.BufferDesc = { size = 256, align = 16, mem = bt.MEM_UPLOAD | bt.MEM_COHERENT, ..0 }
	for i in 0 ..< 6 do
		if bf.new_buffer(&dev, &bd, &bufs[i]) ~= bt.OK then return 21 end
		local p = bufs[i].cpu_va as *u32
		for k in 0 ..< 16 do
			// Each buffer contributes distinct byte lanes so all 4/6 buffers must be read accurately!
			if i == 0 then p[k] = 0xFF000000 | (k as u32)             // R = k, A = 0xFF
			elseif i == 1 then p[k] = ((k as u32) + 16) << 8         // G = k + 16
			elseif i == 2 then p[k] = ((k as u32) + 32) << 16        // B = k + 32
			elseif i == 3 then p[k] = 0x00101010                     // +16 to R,G,B
			elseif i == 4 then p[k] = 0x00010203                     // extra for 6-buf test
			else p[k] = 0x00020100 end
		end
		if bf.buffer_view(&dev, &bufs[i], 0, 256, 0, 4, bt.BUF_USAGE_STORAGE, &bviews[i]) ~= bt.OK then return 22 end
	end

	// Writable 4x4 RGBA8 image (linear on CPU/AMD so compute image_store + fragment sample2d both work!)
	local td_img: bt.TextureDesc = { width = 4, height = 4, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD | bt.MEM_COHERENT, ..0 }
	local img_tex: bt.Texture
	if bf.new_texture(&dev, &td_img, &img_tex) ~= bt.OK then return 23 end
	local img_req: bt.TexReq = { format = bt.FMT_RGBA8, dim = bt.TEX_DIM_2D, width = 4, height = 4, mip_levels = 1, usage = bt.USAGE_SAMPLE | bt.USAGE_STORAGE, ..0 }
	local tv_desc: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, format = bt.FMT_RGBA8, aspect = bt.ASPECT_COLOR, base_mip = 0, mip_count = 1, base_layer = 0, layer_count = 1, ..0 }
	local img_view: bt.TextureView
	if bf.texture_view(&dev, &img_tex, &img_req, &tv_desc, &img_view, &diag) ~= bt.OK then return 24 end

	// Storage buffer for 5-binding table
	local tbd: bt.BufferDesc = { size = lay5.table_bytes + 256, align = 16, mem = bt.MEM_UPLOAD | bt.MEM_COHERENT, ..0 }
	local tbl_buf: bt.Buffer
	if bf.new_buffer(&dev, &tbd, &tbl_buf) ~= bt.OK then return 25 end

	local items5: [5]bt.BindingItem
	for i in 0 ..< 4 do
		items5[i] = { slot = i as u32, kind = bt.BIND_STORAGE_BUF, resource_ptr = (&bviews[i]) as u64, ..0 }
	end
	items5[4] = { slot = 0, kind = bt.BIND_STORAGE_IMG, resource_ptr = (&img_view) as u64, ..0 }
	local tbl5: bt.BindingTable = { ..0 }
	if bf.write_bindings(&dev, &lay5, &tbl_buf, &items5[0], 5, &tbl5, &diag) ~= bt.OK then return 26 end

	// In-flight mutation guard: writing into an in-flight table must fail with ERR_BUSY
	if bf.set_table_in_flight(&tbl5, 1) ~= bt.OK then return 27 end
	if bf.write_bindings(&dev, &lay5, &tbl_buf, &items5[0], 5, &tbl5, &diag) ~= bt.ERR_BUSY or diag.field ~= bt.DIAG_GENERATION then return 28 end
	if bf.set_table_in_flight(&tbl5, 0) ~= bt.OK then return 29 end

	// Create mix4_img compute pipeline + quad sampling graphics pipeline
	local cd: bt.ComputeDesc = { prog = progs.mix4, ..0 }
	local p_mix4: bt.Handle
	if bf.new_compute(&dev, &cd, &p_mix4) ~= bt.OK then return 30 end

	local gd: bt.GfxDesc = { vs = progs.quad_vs, fs = progs.sample_fs, color_count = 1, vb_stride = 16, ..0 }
	gd.color_fmt[0] = bt.FMT_RGBA8
	local p_samp: bt.Handle
	if bf.new_gfx(&dev, &gd, &p_samp) ~= bt.OK then return 31 end

	// Render target 4x4 RGBA8 + fullscreen quad VB
	local td_rt: bt.TextureDesc = { width = 4, height = 4, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_READBACK | bt.MEM_COHERENT, ..0 }
	local rt_tex: bt.Texture
	if bf.new_texture(&dev, &td_rt, &rt_tex) ~= bt.OK then return 32 end

	local vbd: bt.BufferDesc = { size = 256, align = 16, mem = bt.MEM_UPLOAD | bt.MEM_COHERENT, ..0 }
	local vb: bt.Buffer
	if bf.new_buffer(&dev, &vbd, &vb) ~= bt.OK then return 33 end
	local vp = vb.cpu_va as *f32
	// Fullscreen triangle covering [-1,1]x[-1,1] with top-down UVs [0,1]x[0,1]
	vp[0] = -1.0; vp[1] =  1.0; vp[2] = 0.0; vp[3] = 0.0
	vp[4] =  3.0; vp[5] =  1.0; vp[6] = 2.0; vp[7] = 0.0
	vp[8] = -1.0; vp[9] = -3.0; vp[10] = 0.0; vp[11] = 2.0

	// Compile & write sampling BindingTable (1 sampled texture with nearest sampler)
	local b_fs: [1]bt.BindingDecl
	b_fs[0] = { slot = 0, kind = bt.BIND_SAMPLED_TEX, access = bt.ACCESS_READ, shape = bt.SHAPE_TEX_2D, array_len = 1, stages = bt.STAGE_FRAGMENT, ..0 }
	local sig_fs: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_FRAGMENT,
		bindings_ptr = (&b_fs[0]) as u64, binding_count = 1, ..0
	}
	local lay_fs: bt.BindingLayout = { ..0 }
	if bf.compile_layout(&dev, &caps, &sig_fs, &lay_fs, &diag) ~= bt.OK then return 34 end
	local fs_tbl_buf: bt.Buffer
	if bf.new_buffer(&dev, &tbd, &fs_tbl_buf) ~= bt.OK then return 35 end
	local samp: bt.SamplerDesc = { min_filter = bt.FILTER_NEAREST, mag_filter = bt.FILTER_NEAREST, ..0 }
	local item_fs: bt.BindingItem = { slot = 0, kind = bt.BIND_SAMPLED_TEX, resource_ptr = (&img_view) as u64, aux_ptr = (&samp) as u64, ..0 }
	local tbl_fs: bt.BindingTable = { ..0 }
	if bf.write_bindings(&dev, &lay_fs, &fs_tbl_buf, &item_fs, 1, &tbl_fs, &diag) ~= bt.OK then return 36 end

	// Command buffer
	local ibd: bt.BufferDesc = { size = 65536, align = 256, mem = bt.MEM_CMD | bt.MEM_COHERENT, ..0 }
	local ib: bt.Buffer
	if bf.new_buffer(&dev, &ibd, &ib) ~= bt.OK then return 37 end
	local cmd: bt.Cmd = { ..0 }
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 38 end

	// Record 4-buffer + image compute dispatch via BindingTable (ZERO buf_va[3]!)
	local dims: [2]u32
	dims[0] = 4; dims[1] = 4
	local disp: bt.Dispatch = {
		pipeline = p_mix4, gx = 1, gy = 1, gz = 1,
		push_ptr = (&dims[0]) as u64, push_bytes = 8,
		bindings = (&tbl5) as u64, ..0
	}
	if bf.dispatch(&cmd, &disp) ~= bt.OK then return 39 end
	if bf.barrier(&cmd, bt.BARRIER_COMPUTE | bt.BARRIER_TO_GFX | bt.BARRIER_TO_HOST) ~= bt.OK then return 40 end

	// Sample the compute-written image in a fragment pass via BindingTable
	local pass: bt.Pass = { color_count = 1, vp = { x = 0, y = 0, w = 4, h = 4 }, ..0 }
	pass.color[0] = { tex = rt_tex.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, clear_r = 0.0, clear_g = 0.0, clear_b = 0.0, clear_a = 1.0 }
	if bf.begin_pass(&cmd, &pass) ~= bt.OK then return 41 end
	local dr: bt.Draw = { pipeline = p_samp, vb_va = vb.gpu_va, count = 3, instances = 1, vb_stride = 16, bindings = (&tbl_fs) as u64, ..0 }
	if bf.draw(&cmd, &dr) ~= bt.OK then return 42 end
	if bf.end_pass(&cmd) ~= bt.OK then return 43 end
	if bf.barrier(&cmd, bt.BARRIER_GFX | bt.BARRIER_TO_HOST) ~= bt.OK then return 44 end
	if bf.finish(&cmd) ~= bt.OK then return 45 end

	local fence: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 46 end
	if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 47 end

	// Verify all 16 sampled pixels in rt_tex match exact sum of all 4 buffers!
	for y in 0 ..< 4 do
		local row = (rt_tex.cpu_va + (y as u64) * (rt_tex.pitch as u64)) as *const u32
		for x in 0 ..< 4 do
			local idx = (y * 4 + x) as u32
			local expected = (0xFF000000 | idx) + ((idx + 16) << 8) + ((idx + 32) << 16) + 0x00101010
			local got = row[x]
			out_pixels[idx] = got
			if got ~= expected then return 48 end
		end
	end

	// ── B. More than 4 bindings: 6 buffers + 1 writable image (7 bindings) ──
	local b7: [7]bt.BindingDecl
	for i in 0 ..< 6 do
		b7[i] = { slot = i as u32, kind = bt.BIND_STORAGE_BUF, access = bt.ACCESS_READ, shape = bt.SHAPE_RAW_BUF, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	end
	b7[6] = { slot = 0, kind = bt.BIND_STORAGE_IMG, access = bt.ACCESS_WRITE, shape = bt.SHAPE_TEX_2D, array_len = 1, stages = bt.STAGE_COMPUTE, ..0 }
	local sig7: bt.ProgramSignature = {
		magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_COMPUTE,
		bindings_ptr = (&b7[0]) as u64, binding_count = 7, push_bytes = 8, required_ops = bt.SHADER_OP_IMAGE_STORE, ..0
	}
	local lay7: bt.BindingLayout = { ..0 }
	if bf.compile_layout(&dev, &caps, &sig7, &lay7, &diag) ~= bt.OK or lay7.mode ~= bt.LAYOUT_TABLE then return 50 end
	local tbl7_buf: bt.Buffer
	local tbd7: bt.BufferDesc = { size = lay7.table_bytes + 256, align = 16, mem = bt.MEM_UPLOAD | bt.MEM_COHERENT, ..0 }
	if bf.new_buffer(&dev, &tbd7, &tbl7_buf) ~= bt.OK then return 51 end
	local items7: [7]bt.BindingItem
	for i in 0 ..< 6 do
		items7[i] = { slot = i as u32, kind = bt.BIND_STORAGE_BUF, resource_ptr = (&bviews[i]) as u64, ..0 }
	end
	items7[6] = { slot = 0, kind = bt.BIND_STORAGE_IMG, resource_ptr = (&img_view) as u64, ..0 }
	local tbl7: bt.BindingTable = { ..0 }
	if bf.write_bindings(&dev, &lay7, &tbl7_buf, &items7[0], 7, &tbl7, &diag) ~= bt.OK then return 52 end

	local cd6: bt.ComputeDesc = { prog = progs.sum6, ..0 }
	local p_sum6: bt.Handle
	if bf.new_compute(&dev, &cd6, &p_sum6) ~= bt.OK then return 53 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 54 end
	local disp6: bt.Dispatch = {
		pipeline = p_sum6, gx = 1, gy = 1, gz = 1,
		push_ptr = (&dims[0]) as u64, push_bytes = 8,
		bindings = (&tbl7) as u64, ..0
	}
	if bf.dispatch(&cmd, &disp6) ~= bt.OK then return 55 end
	if bf.barrier(&cmd, bt.BARRIER_COMPUTE | bt.BARRIER_TO_HOST) ~= bt.OK then return 56 end
	if bf.finish(&cmd) ~= bt.OK then return 57 end
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 58 end
	if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 59 end

	for y in 0 ..< 4 do
		local row = (img_tex.cpu_va + (y as u64) * (img_tex.pitch as u64)) as *const u32
		for x in 0 ..< 4 do
			local idx = (y * 4 + x) as u32
			local expected = (0xFF000000 | idx) + ((idx + 16) << 8) + ((idx + 32) << 16) + 0x00101010 + 0x00010203 + 0x00020100
			if row[x] ~= expected then return 60 end
		end
	end

	// ── C. Shorter rebind (2-slot -> 1-slot view clears retired slot 1) on CPU ──
	if kind == bt.BACKEND_CPU then
		local b_fs2: [2]bt.BindingDecl
		b_fs2[0] = { slot = 0, kind = bt.BIND_SAMPLED_TEX, access = bt.ACCESS_READ, shape = bt.SHAPE_TEX_2D, array_len = 1, stages = bt.STAGE_FRAGMENT, ..0 }
		b_fs2[1] = { slot = 1, kind = bt.BIND_SAMPLED_TEX, access = bt.ACCESS_READ, shape = bt.SHAPE_TEX_2D, array_len = 1, stages = bt.STAGE_FRAGMENT, ..0 }
		local sig_fs2: bt.ProgramSignature = {
			magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, stages = bt.STAGE_FRAGMENT,
			bindings_ptr = (&b_fs2[0]) as u64, binding_count = 2, ..0
		}
		local lay_fs2: bt.BindingLayout = { ..0 }
		if bf.compile_layout(&dev, &caps, &sig_fs2, &lay_fs2, &diag) ~= bt.OK then return 61 end
		local items_fs2: [2]bt.BindingItem
		items_fs2[0] = { slot = 0, kind = bt.BIND_SAMPLED_TEX, resource_ptr = (&img_view) as u64, aux_ptr = (&samp) as u64, ..0 }
		items_fs2[1] = { slot = 1, kind = bt.BIND_SAMPLED_TEX, resource_ptr = (&img_view) as u64, aux_ptr = (&samp) as u64, ..0 }
		local tbl_fs2: bt.BindingTable = { ..0 }
		if bf.write_bindings(&dev, &lay_fs2, &fs_tbl_buf, &items_fs2[0], 2, &tbl_fs2, &diag) ~= bt.OK then return 62 end
		local short_view: bt.BindingTable = { ..0 }
		if bf.binding_table_view(&tbl_fs2, 1, 0, &short_view, &diag) ~= bt.OK then return 63 end
		local gd2: bt.GfxDesc = { vs = progs.quad_vs, fs = progs.sample2_fs, color_count = 1, vb_stride = 16, ..0 }
		gd2.color_fmt[0] = bt.FMT_RGBA8
		local p_samp2: bt.Handle
		if bf.new_gfx(&dev, &gd2, &p_samp2) ~= bt.OK then return 64 end
		// Draw with 2 slots, then immediately rebind with 1-slot view: slot 1 MUST read 0, not stale img_view!
		if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 65 end
		if bf.begin_pass(&cmd, &pass) ~= bt.OK then return 66 end
		local dr2: bt.Draw = { pipeline = p_samp2, vb_va = vb.gpu_va, count = 3, instances = 1, vb_stride = 16, bindings = (&tbl_fs2) as u64, ..0 }
		if bf.draw(&cmd, &dr2) ~= bt.OK then return 67 end
		dr2.bindings = (&short_view) as u64
		if bf.draw(&cmd, &dr2) ~= bt.OK then return 68 end
		if bf.end_pass(&cmd) ~= bt.OK then return 69 end
		if bf.finish(&cmd) ~= bt.OK then return 70 end
		if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 71 end
		if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 72 end
		local got0 = (rt_tex.cpu_va as *const u32)[0]
		local exp0 = (img_tex.cpu_va as *const u32)[0]
		if got0 ~= exp0 then return 73 end
		bf.free_pipeline(&dev, (p_samp2.id as u64) | ((p_samp2.gen as u64) << 32))
	end

	// ── D. Stale table rejection BEFORE advancing command cursor ──
	if bf.free_buffer(&dev, &tbl_buf) ~= bt.OK then return 74 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 75 end
	local cur_before = cmd.cursor
	if bf.dispatch(&cmd, &disp) ~= bt.ERR_STALE or cmd.cursor ~= cur_before then return 76 end
	bf.finish(&cmd)

	// Cleanup & zero-leak check
	bf.free_pipeline(&dev, (p_mix4.id as u64) | ((p_mix4.gen as u64) << 32))
	bf.free_pipeline(&dev, (p_sum6.id as u64) | ((p_sum6.gen as u64) << 32))
	bf.free_pipeline(&dev, (p_samp.id as u64) | ((p_samp.gen as u64) << 32))
	bf.free_buffer(&dev, &tbl7_buf)
	bf.free_buffer(&dev, &fs_tbl_buf)
	bf.free_buffer(&dev, &vb)
	bf.free_buffer(&dev, &ib)
	for i in 0 ..< 6 do bf.free_buffer(&dev, &bufs[i]) end
	bf.free_texture(&dev, &img_tex)
	bf.free_texture(&dev, &rt_tex)
	local leaked = dev.res_alive
	bf.close(&dev)
	if leaked ~= 0 then return 79 end
	return 0
end

end
EOF
"$HYDRO" compile --reproducible "$TMP/probe.hydro" -o "$TMP/probe.asm"

build_and_run() {
	local label="$1" target="$2" gpu_tgt="$3" kind_const="$4" dev_idx="$5" isa_const="$6" runner="$7"
	local out_bin="$TMP/run_${label}"
	cat > "$TMP/main_${label}.asm" <<EOF
import "std/host_exe.asm" as host
import "std/bifrost/types.asm" as bt
import "std/bifrost/static.asm" as bf
import "shaders.asm" as sh
import "probe.asm" as probe

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main_entry)
emit bf.core
emit probe.text

main_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(progs: probe.Progs, pixels: u32[16]), align 16
			addr_stack @a0, frame.progs
			movi @a1, probe.Progs.SIZE
			t0 = 0
			t1 = 0
			while t0 <u a1 do
				mem64[a0 + t0] = t1
				t0 += 8
			end
			// Populate Progs
			t0:32 = bt.ProgramKind.NATIVE
			mem32[a0 + probe.Progs.mix4 + bt.Program.kind] = t0:32
			mem32[a0 + probe.Progs.sum6 + bt.Program.kind] = t0:32
			mem32[a0 + probe.Progs.quad_vs + bt.Program.kind] = t0:32
			mem32[a0 + probe.Progs.sample_fs + bt.Program.kind] = t0:32
			mem32[a0 + probe.Progs.sample2_fs + bt.Program.kind] = t0:32
			t0:32 = $isa_const
			mem32[a0 + probe.Progs.mix4 + bt.Program.isa_id] = t0:32
			mem32[a0 + probe.Progs.sum6 + bt.Program.isa_id] = t0:32
			mem32[a0 + probe.Progs.quad_vs + bt.Program.isa_id] = t0:32
			mem32[a0 + probe.Progs.sample_fs + bt.Program.isa_id] = t0:32
			mem32[a0 + probe.Progs.sample2_fs + bt.Program.isa_id] = t0:32

			addr.near @t0, k_mix4
			mem64[a0 + probe.Progs.mix4 + bt.Program.code_ptr] = t0
			movi @t0, k_mix4.SIZE
			mem64[a0 + probe.Progs.mix4 + bt.Program.code_bytes] = t0
			movi @t0:32, k_mix4.INSTRLEN
			mem32[a0 + probe.Progs.mix4 + bt.Program.instr_units] = t0:32
			movi @t0:32, k_mix4.FULLREGS
			mem32[a0 + probe.Progs.mix4 + bt.Program.full_regs] = t0:32
			movi @t0:32, k_mix4.BUF_CBASE
			mem32[a0 + probe.Progs.mix4 + bt.Program.buf_cbase] = t0:32
			movi @t0:32, k_mix4.LOCAL_X
			mem32[a0 + probe.Progs.mix4 + bt.Program.local_x] = t0:32
			movi @t0:32, k_mix4.LOCAL_Y
			mem32[a0 + probe.Progs.mix4 + bt.Program.local_y] = t0:32
			movi @t0:32, k_mix4.LOCAL_Z
			mem32[a0 + probe.Progs.mix4 + bt.Program.local_z] = t0:32
			movi @t0:32, k_mix4.NUM_BUFS
			mem32[a0 + probe.Progs.mix4 + bt.Program.num_bufs] = t0:32

			addr.near @t0, k_sum6
			mem64[a0 + probe.Progs.sum6 + bt.Program.code_ptr] = t0
			movi @t0, k_sum6.SIZE
			mem64[a0 + probe.Progs.sum6 + bt.Program.code_bytes] = t0
			movi @t0:32, k_sum6.INSTRLEN
			mem32[a0 + probe.Progs.sum6 + bt.Program.instr_units] = t0:32
			movi @t0:32, k_sum6.FULLREGS
			mem32[a0 + probe.Progs.sum6 + bt.Program.full_regs] = t0:32
			movi @t0:32, k_sum6.BUF_CBASE
			mem32[a0 + probe.Progs.sum6 + bt.Program.buf_cbase] = t0:32
			movi @t0:32, k_sum6.LOCAL_X
			mem32[a0 + probe.Progs.sum6 + bt.Program.local_x] = t0:32
			movi @t0:32, k_sum6.LOCAL_Y
			mem32[a0 + probe.Progs.sum6 + bt.Program.local_y] = t0:32
			movi @t0:32, k_sum6.LOCAL_Z
			mem32[a0 + probe.Progs.sum6 + bt.Program.local_z] = t0:32
			movi @t0:32, k_sum6.NUM_BUFS
			mem32[a0 + probe.Progs.sum6 + bt.Program.num_bufs] = t0:32

			addr.near @t0, k_vs
			mem64[a0 + probe.Progs.quad_vs + bt.Program.code_ptr] = t0
			movi @t0, k_vs.SIZE
			mem64[a0 + probe.Progs.quad_vs + bt.Program.code_bytes] = t0
			movi @t0:32, k_vs.INSTRLEN
			mem32[a0 + probe.Progs.quad_vs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_vs.FULLREGS
			mem32[a0 + probe.Progs.quad_vs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_vs.CONSTVEC4S
			mem32[a0 + probe.Progs.quad_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_fs
			mem64[a0 + probe.Progs.sample_fs + bt.Program.code_ptr] = t0
			movi @t0, k_fs.SIZE
			mem64[a0 + probe.Progs.sample_fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_fs.INSTRLEN
			mem32[a0 + probe.Progs.sample_fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_fs.FULLREGS
			mem32[a0 + probe.Progs.sample_fs + bt.Program.full_regs] = t0:32

			addr.near @t0, k_fs2
			mem64[a0 + probe.Progs.sample2_fs + bt.Program.code_ptr] = t0
			movi @t0, k_fs2.SIZE
			mem64[a0 + probe.Progs.sample2_fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_fs2.INSTRLEN
			mem32[a0 + probe.Progs.sample2_fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_fs2.FULLREGS
			mem32[a0 + probe.Progs.sample2_fs + bt.Program.full_regs] = t0:32

			a2 := a0
			a0 = $kind_const
			a1 = $dev_idx
			addr_stack @a3, frame.pixels
			invoke probe.run_test
		end
		ret
	end

align 256
k_mix4: emit sh.mix4_img as $gpu_tgt
align 256
k_sum6: emit sh.sum6_img as $gpu_tgt
align 256
k_vs: emit sh.quad_vs as $gpu_tgt
align 256
k_fs: emit sh.sample_fs as $gpu_tgt
align 256
k_fs2: emit sh.sample2_fs as $gpu_tgt
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
	"$SAP" build -t "$target" --gpu "$8" -I "$TMP" "$TMP/main_${label}.asm" -o "$out_bin"
	chmod +x "$out_bin"
	if [ -n "$runner" ]; then
		"$runner" "$out_bin"
	else
		"$out_bin"
	fi
	echo "[PASS] bifrost_bindings $label"
}

build_and_run "cpu_x64" "sysv_x64" "cpu_x64_avx2" "bt.BACKEND_CPU" 0 "bt.ISA_CPU_AVX2" "" "cpu"
QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
if [ -n "$QEMU_A64" ]; then
	build_and_run "cpu_a64" "aapcs64" "cpu_a64_neon" "bt.BACKEND_CPU" 0 "bt.ISA_CPU_NEON" "$QEMU_A64" "cpu"
fi

# Live AMD RDNA2 silicon (all available render nodes)
if [ -e /dev/dri/renderD128 ]; then
	build_and_run "amd_dgpu" "sysv_x64" "amd_rdna2" "bt.BACKEND_AMD" 0 "bt.ISA_AMD_RDNA2" "" "amd_rdna2"
fi
if [ -e /dev/dri/renderD129 ]; then
	build_and_run "amd_igpu" "sysv_x64" "amd_rdna2" "bt.BACKEND_AMD" 1 "bt.ISA_AMD_RDNA2" "" "amd_rdna2"
fi

echo "ALL BIFROST MILESTONE 3 BINDING TESTS PASSED!"
