#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_gfx_facade.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/imp_common.asm" <<'EOF'
import "std/gpu/rhi/device.asm" as gd
import "std/gpu/rhi/backend_headless.hydro" as hl
import "std/gpu/rhi/facade.asm" as gfx
import "std/gpu/rhi/backend_vk13.asm" as bvk
import "std/gpu/rhi/backend_ruby.asm" as bruby
EOF

for target in sysv_x64 aapcs64; do
	"$KY" build --target "$target" "$TMP/imp_common.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done

cat > "$TMP/imp_metal.asm" <<'EOF'
import "std/gpu/rhi/backend_metal.asm" as bmtl
EOF
"$KY" build --target darwin_a64 "$TMP/imp_metal.asm" -o "$TMP/imp_metal.bin"
if [ "$(wc -c < "$TMP/imp_metal.bin")" -ne 0 ]; then
	echo "FAIL: backend_metal.asm emitted non-zero bytes on import"
	exit 1
fi

cat > "$TMP/imp_d3d12.asm" <<'EOF'
import "std/gpu/rhi/backend_d3d12.asm" as bd12
EOF
"$KY" build --target win64_x64 "$TMP/imp_d3d12.asm" -o "$TMP/imp_d3d12.bin"
if [ "$(wc -c < "$TMP/imp_d3d12.bin")" -ne 0 ]; then
	echo "FAIL: backend_d3d12.asm emitted non-zero bytes on import"
	exit 1
fi

if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/std/gpu/rhi/backend_headless.hydro"; then
	echo "FAIL: backend_headless.asm must have 0 syscall instructions (Layer 1 freestanding)"
	exit 1
fi
echo "PASS: 0-byte import verified across all targets; backend_headless.asm is Layer 1 freestanding."

echo "=== 2. Pin-Safe Lint & Format Gate (all 6 ABIs) ==="
for f in std/gpu/rhi/device.asm std/gpu/rhi/backend_headless.hydro std/gpu/rhi/facade.asm; do
	"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
echo "PASS: device.asm, backend_headless.asm, facade.asm -> 0 errors, 0 findings across all 6 ABIs."

echo "=== 3. 6-ABI Pin-Safe Contract Proofs (device + backend_headless + facade) ==="
cat > "$TMP/chk_6abi.asm" <<'EOF'
import "std/gpu/rhi/device.asm" as gd
import "std/gpu/rhi/backend_headless.hydro" as hl
import "std/gpu/rhi/facade.asm" as gfx

pin rt @ sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28

org 0x400000
emit hl.text
emit gfx.text
EOF

OUT_6ABI=$("$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts "$TMP/chk_6abi.asm" 2>&1)
CNT_6ABI=$(printf '%s\n' "$OUT_6ABI" | grep -c '73 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$CNT_6ABI" -ne 6 ]; then
	printf '%s\n' "$OUT_6ABI"
	echo "FAIL: expected 73 proven, 0 violated, 0 unproven across all 6 ABIs (got $CNT_6ABI/6)"
	exit 1
fi
echo "PASS: 73/73 contracts PROVEN across all 6 ABIs (pin-safe)."

echo "=== 4. Hardware Backend Contract Proofs (vk13, metal, d3d12, ruby) ==="
cat > "$TMP/chk_vk13.asm" <<'EOF'
import "std/gpu/vk/rt.hydro" as vkrt
import "std/gpu/vk/linux.asm" as vkl
import "std/gpu/rhi/backend_vk13.asm" as bvk
pin rt @ sysv_x64:r15, win64_x64:r15, aapcs64:x28, win64_a64:x28
org 0x400000
emit vkrt.text
emit vkl.text
emit bvk.text
EOF
"$KY" check --target sysv_x64,aapcs64,win64_x64,win64_a64 --contracts "$TMP/chk_vk13.asm" >/dev/null

cat > "$TMP/chk_metal.asm" <<'EOF'
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as mgfx
import "std/gpu/rhi/backend_metal.asm" as bmtl
pin rt @ darwin_a64:x28, darwin_x64:r15
org 0x400000
emit mtl.text
emit mgfx.text
emit bmtl.text
EOF
"$KY" check --target darwin_a64,darwin_x64 --contracts "$TMP/chk_metal.asm" >/dev/null

cat > "$TMP/chk_d3d12.asm" <<'EOF'
import "std/gpu/d3d12/rt.hydro" as d12rt
import "std/gpu/rhi/backend_d3d12.asm" as bd12
pin rt @ win64_x64:r15, win64_a64:x28
org 0x400000
emit d12rt.text
emit bd12.text
EOF
"$KY" check --target win64_x64,win64_a64 --contracts "$TMP/chk_d3d12.asm" >/dev/null

cat > "$TMP/chk_ruby.asm" <<'EOF'
import "std/gpu/rhi/backend_ruby.asm" as bruby
pin rt @ sysv_x64:r15, aapcs64:x28
org 0x400000
emit bruby.text
EOF
"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/chk_ruby.asm" >/dev/null
echo "PASS: backend_vk13 (4 ABIs), backend_metal (2 ABIs), backend_d3d12 (2 ABIs), backend_ruby (2 ABIs) all contract-proven."

echo "=== 5. Dual-Arch Runtime Verification (Compute + Triangle Rasterization + Z-Buffer + CRC32C) ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/io.asm" as osio
import "std/gpu/rhi/device.asm" as gd
import "std/gpu/rhi/backend_headless.hydro" as hl
import "std/gpu/rhi/facade.asm" as gfx
import "std/gpu/shader_ir.hydro" as shir
import "std/hash/crc32c.hydro" as crc32c

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

emit osio.text
emit hl.text
emit gfx.text
emit crc32c.rodata
emit crc32c.text

// Helper: print 8 hex digits of u32 in arg0 + newline to stdout
print_hex32:
	do
		let val @ abi.s0, i @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.s0, abi.s1, abi.lr, locals(buf: u8[16]), align 16
			val := a0
			i = 0
			addr_stack @a1, frame.buf
			while i <u 8 do
				t0 := val
				t0 >>= 28
				t0 &= 15
				if t0 <u 10 then
					t0 += 48
				else
					t0 += 87
				end
				mem8[a1 + i] = t0
				val <<= 4
				i += 1
			end
			t0 = 10
			mem8[a1 + 8] = t0
			a0 = 1
			a2 = 9
			invoke osio.write_all
		end
		ret
	end

// Mock backend dev_init that fails (-1) to verify dev_init_ops cleanup
mock_fail_init:
	do
		let r0 @ abi.ret0
		r0 = -1
		ret
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let dev_p @ abi.s0, cmd_p @ abi.s1, idx @ abi.s2, tmp_s @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, locals(dev: gd.GfxDevice, ddesc: gd.GfxDeviceDesc, cmd: gd.GfxCmdBuf, bdesc: gd.GfxBufferDesc, tdesc: gd.GfxTexDesc, pdesc: gd.GfxPipelineDesc, disp: gd.GfxDispatchDesc, pass: gd.GfxPassDesc, draw: gd.GfxDrawDesc, sc: gd.GfxSwapchain, scdesc: gd.GfxSwapchainDesc, mock_ops: gd.GfxBackendOps, mock_dev: gd.GfxDevice, h_in: gd.GfxHandle, h_out: gd.GfxHandle, h_cs: gd.GfxHandle, h_vb: gd.GfxHandle, h_col: gd.GfxHandle, h_dep: gd.GfxHandle, h_dep_bad: gd.GfxHandle, h_gfx: gd.GfxHandle, h_sw: gd.GfxHandle, h_tmp: gd.GfxHandle, cs_ir: shir.ShaderIr, vs_ir: shir.ShaderIr, fs_ir: shir.ShaderIr, in_data: u32[16], out_data: u32[16], rgba_out: u8[256]), align 16
			addr_stack @dev_p, frame.dev
			addr_stack @cmd_p, frame.cmd

			// 1. Initialize headless device via facade.dev_init
			t0 = gd.GFX_BACKEND_HEADLESS
			mem32[stack + frame.ddesc + gd.GfxDeviceDesc.backend_kind] = t0
			t0 = 0
			mem32[stack + frame.ddesc + gd.GfxDeviceDesc.flags] = t0
			movi @t0, g_arena
			mem64[stack + frame.ddesc + gd.GfxDeviceDesc.arena_ptr] = t0
			movi @t0, 65536
			mem64[stack + frame.ddesc + gd.GfxDeviceDesc.arena_cap] = t0
			t0 = 0
			mem64[stack + frame.ddesc + gd.GfxDeviceDesc.native_ctx] = t0
			mem64[stack + frame.ddesc + gd.GfxDeviceDesc.native_aux] = t0

			a0 := dev_p
			addr_stack @a1, frame.ddesc
			invoke gfx.dev_init
			if r0 ~= 0 then
				r0 = 10
				goto .exit
			end

			// 2. Test A: Compute Dispatch — out[gid] = in[gid] * 3 + 1016 (16 elements)
			idx = 0
			addr_stack @a1, frame.in_data
			while idx <u 16 do
				mem32[a1 + idx * 4] = idx
				idx += 1
			end

			t0 = 64
			mem64[stack + frame.bdesc + gd.GfxBufferDesc.size] = t0
			t0 = gd.GFX_BUF_STORAGE | gd.GFX_BUF_HOST_VISIBLE
			mem32[stack + frame.bdesc + gd.GfxBufferDesc.usage] = t0
			t0 = 4
			mem32[stack + frame.bdesc + gd.GfxBufferDesc.stride] = t0
			t0 = 0
			mem64[stack + frame.bdesc + gd.GfxBufferDesc.init_data] = t0

			a0 := dev_p
			addr_stack @a1, frame.bdesc
			addr_stack @a2, frame.h_in
			invoke gfx.buf_create
			if r0 ~= 0 then
				r0 = 11
				goto .exit
			end

			a0 := dev_p
			addr_stack @a1, frame.bdesc
			addr_stack @a2, frame.h_out
			invoke gfx.buf_create
			if r0 ~= 0 then
				r0 = 12
				goto .exit
			end

			a0 := dev_p
			a1 = mem64[stack + frame.h_in]
			addr_stack @a2, frame.in_data
			a3 = 64
			invoke gfx.buf_upload
			if r0 ~= 0 then
				r0 = 13
				goto .exit
			end

			// Setup compute ShaderIr
			addr.near @t0, g_cs_ops
			mem64[stack + frame.cs_ir + shir.ShaderIr.ops] = t0
			t0 = 11
			mem64[stack + frame.cs_ir + shir.ShaderIr.count] = t0
			mem64[stack + frame.cs_ir + shir.ShaderIr.cap] = t0
			t0 = 4
			mem32[stack + frame.cs_ir + shir.ShaderIr.local_x] = t0
			t0 = 1
			mem32[stack + frame.cs_ir + shir.ShaderIr.local_y] = t0
			mem32[stack + frame.cs_ir + shir.ShaderIr.local_z] = t0
			t0 = 2
			mem32[stack + frame.cs_ir + shir.ShaderIr.num_bufs] = t0

			t0 = gd.GFX_PIPE_COMPUTE
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.kind] = t0
			addr_stack @t0, frame.cs_ir
			mem64[stack + frame.pdesc + gd.GfxPipelineDesc.cs_or_vs] = t0
			t0 = 0
			mem64[stack + frame.pdesc + gd.GfxPipelineDesc.fs] = t0

			a0 := dev_p
			addr_stack @a1, frame.pdesc
			addr_stack @a2, frame.h_cs
			invoke gfx.pipe_create
			if r0 ~= 0 then
				r0 = 14
				goto .exit
			end

			// Dispatch 4 workgroups x 4 threads = 16 elements
			a0 := dev_p
			a1 := cmd_p
			invoke gfx.cmd_begin
			if r0 ~= 0 then
				r0 = 15
				goto .exit
			end

			t0 = mem64[stack + frame.h_cs]
			mem64[stack + frame.disp + gd.GfxDispatchDesc.pipeline] = t0
			t0 = mem64[stack + frame.h_in]
			mem64[stack + frame.disp + gd.GfxDispatchDesc.buf0] = t0
			t0 = mem64[stack + frame.h_out]
			mem64[stack + frame.disp + gd.GfxDispatchDesc.buf1] = t0
			t0 = 0
			mem64[stack + frame.disp + gd.GfxDispatchDesc.buf2] = t0
			mem64[stack + frame.disp + gd.GfxDispatchDesc.buf3] = t0
			mem64[stack + frame.disp + gd.GfxDispatchDesc.uniform_buf] = t0
			mem64[stack + frame.disp + gd.GfxDispatchDesc.push_ptr] = t0
			t0 = 4
			mem32[stack + frame.disp + gd.GfxDispatchDesc.grid_x] = t0
			t0 = 1
			mem32[stack + frame.disp + gd.GfxDispatchDesc.grid_y] = t0
			mem32[stack + frame.disp + gd.GfxDispatchDesc.grid_z] = t0
			t0 = 0
			mem32[stack + frame.disp + gd.GfxDispatchDesc.push_bytes] = t0

			a0 := cmd_p
			addr_stack @a1, frame.disp
			invoke gfx.cmd_dispatch
			if r0 ~= 0 then
				r0 = 16
				goto .exit
			end

			a0 := cmd_p
			a1 = gd.GFX_BARRIER_COMPUTE_TO_GRAPHICS
			invoke gfx.cmd_barrier

			a0 := cmd_p
			invoke gfx.cmd_end
			a0 := dev_p
			a1 := cmd_p
			invoke gfx.cmd_submit
			a0 := dev_p
			a1 := cmd_p
			invoke gfx.cmd_wait

			// Readback & verify out[i] == i * 3 + 1016
			a0 := dev_p
			a1 = mem64[stack + frame.h_out]
			addr_stack @a2, frame.out_data
			a3 = 64
			invoke gfx.buf_readback
			if r0 ~= 0 then
				r0 = 17
				goto .exit
			end

			idx = 0
			addr_stack @a1, frame.out_data
			while idx <u 16 do
				t0 = mem32[a1 + idx * 4]
				t1 := idx
				a2 = 3
				t1 *= a2
				t1 += 1016
				if t0:32 ~= t1:32 then
					r0 = 18
					goto .exit
				end
				idx += 1
			end

			// 3. Test B: Triangle Rasterization + Z-Buffer + tex_readback + CRC32C
			// Color texture 8x8 RGBA8_UNORM
			t0 = 8
			mem32[stack + frame.tdesc + gd.GfxTexDesc.width] = t0
			mem32[stack + frame.tdesc + gd.GfxTexDesc.height] = t0
			t0 = 1
			mem32[stack + frame.tdesc + gd.GfxTexDesc.depth] = t0
			mem32[stack + frame.tdesc + gd.GfxTexDesc.mip_levels] = t0
			t0 = gd.GFX_FMT_RGBA8_UNORM
			mem32[stack + frame.tdesc + gd.GfxTexDesc.format] = t0
			t0 = gd.GFX_TEX_COLOR_ATTACHMENT | gd.GFX_TEX_TRANSFER_SRC
			mem32[stack + frame.tdesc + gd.GfxTexDesc.usage] = t0
			t0 = gd.GFX_FILTER_NEAREST
			mem32[stack + frame.tdesc + gd.GfxTexDesc.filter] = t0

			a0 := dev_p
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.h_col
			invoke gfx.tex_create
			if r0 ~= 0 then
				r0 = 20
				goto .exit
			end

			// Depth texture 8x8 D32_FLOAT
			t0 = gd.GFX_FMT_D32_FLOAT
			mem32[stack + frame.tdesc + gd.GfxTexDesc.format] = t0
			t0 = gd.GFX_TEX_DEPTH_ATTACHMENT
			mem32[stack + frame.tdesc + gd.GfxTexDesc.usage] = t0
			a0 := dev_p
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.h_dep
			invoke gfx.tex_create
			if r0 ~= 0 then
				r0 = 21
				goto .exit
			end

			// Vertex buffer (15 vertices * 32 bytes = 480 bytes: 3 valid tris + 1 behind-camera + 1 NaN tri)
			t0 = 480
			mem64[stack + frame.bdesc + gd.GfxBufferDesc.size] = t0
			t0 = gd.GFX_BUF_VERTEX
			mem32[stack + frame.bdesc + gd.GfxBufferDesc.usage] = t0
			t0 = 32
			mem32[stack + frame.bdesc + gd.GfxBufferDesc.stride] = t0
			addr.near @t0, g_verts
			mem64[stack + frame.bdesc + gd.GfxBufferDesc.init_data] = t0
			a0 := dev_p
			addr_stack @a1, frame.bdesc
			addr_stack @a2, frame.h_vb
			invoke gfx.buf_create
			if r0 ~= 0 then
				r0 = 22
				goto .exit
			end

			// VS & FS ShaderIr
			addr.near @t0, g_vs_ops
			mem64[stack + frame.vs_ir + shir.ShaderIr.ops] = t0
			t0 = 9
			mem64[stack + frame.vs_ir + shir.ShaderIr.count] = t0
			mem64[stack + frame.vs_ir + shir.ShaderIr.cap] = t0

			addr.near @t0, g_fs_ops
			mem64[stack + frame.fs_ir + shir.ShaderIr.ops] = t0
			t0 = 5
			mem64[stack + frame.fs_ir + shir.ShaderIr.count] = t0
			mem64[stack + frame.fs_ir + shir.ShaderIr.cap] = t0

			t0 = gd.GFX_PIPE_GRAPHICS
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.kind] = t0
			t0 = gd.GFX_FMT_RGBA8_UNORM
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.color_format] = t0
			t0 = gd.GFX_FMT_D32_FLOAT
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.depth_format] = t0
			t0 = gd.GFX_CULL_NONE
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.cull_mode] = t0
			t0 = gd.GFX_FRONT_CCW
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.front_face] = t0
			t0 = gd.GFX_CMP_LESS
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.depth_cmp] = t0
			t0 = 1
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.depth_write] = t0
			t0 = 32
			mem32[stack + frame.pdesc + gd.GfxPipelineDesc.vb_stride] = t0
			addr_stack @t0, frame.vs_ir
			mem64[stack + frame.pdesc + gd.GfxPipelineDesc.cs_or_vs] = t0
			addr_stack @t0, frame.fs_ir
			mem64[stack + frame.pdesc + gd.GfxPipelineDesc.fs] = t0

			a0 := dev_p
			addr_stack @a1, frame.pdesc
			addr_stack @a2, frame.h_gfx
			invoke gfx.pipe_create
			if r0 ~= 0 then
				r0 = 23
				goto .exit
			end

			// Record render pass + draw 9 vertices (3 triangles)
			a0 := dev_p
			a1 := cmd_p
			invoke gfx.cmd_begin

			t0 = mem64[stack + frame.h_col]
			mem64[stack + frame.pass + gd.GfxPassDesc.color_tex] = t0
			t0 = mem64[stack + frame.h_dep]
			mem64[stack + frame.pass + gd.GfxPassDesc.depth_tex] = t0
			t0 = gd.GFX_LOAD_CLEAR
			mem32[stack + frame.pass + gd.GfxPassDesc.color_load] = t0
			mem32[stack + frame.pass + gd.GfxPassDesc.depth_load] = t0
			t0 = gd.GFX_STORE_STORE
			mem32[stack + frame.pass + gd.GfxPassDesc.color_store] = t0
			mem32[stack + frame.pass + gd.GfxPassDesc.depth_store] = t0
			t0 = 0
			mem32[stack + frame.pass + gd.GfxPassDesc.clear_r] = t0
			mem32[stack + frame.pass + gd.GfxPassDesc.clear_g] = t0
			movi @t0, 0x3E800000 // 0.25f
			mem32[stack + frame.pass + gd.GfxPassDesc.clear_b] = t0
			movi @t0, 0x3F800000 // 1.0f
			mem32[stack + frame.pass + gd.GfxPassDesc.clear_a] = t0
			mem32[stack + frame.pass + gd.GfxPassDesc.clear_depth] = t0

			a0 := cmd_p
			addr_stack @a1, frame.pass
			invoke gfx.cmd_begin_pass
			if r0 ~= 0 then
				r0 = 24
				goto .exit
			end

			t0 = mem64[stack + frame.h_gfx]
			mem64[stack + frame.draw + gd.GfxDrawDesc.pipeline] = t0
			t0 = mem64[stack + frame.h_vb]
			mem64[stack + frame.draw + gd.GfxDrawDesc.vertex_buf] = t0
			t0 = 0
			mem64[stack + frame.draw + gd.GfxDrawDesc.index_buf] = t0
			mem64[stack + frame.draw + gd.GfxDrawDesc.uniform_buf] = t0
			mem64[stack + frame.draw + gd.GfxDrawDesc.tex0] = t0
			mem64[stack + frame.draw + gd.GfxDrawDesc.push_ptr] = t0
			t0 = 15
			mem32[stack + frame.draw + gd.GfxDrawDesc.vertex_count] = t0
			t0 = 1
			mem32[stack + frame.draw + gd.GfxDrawDesc.instance_count] = t0
			t0 = 0
			mem32[stack + frame.draw + gd.GfxDrawDesc.first_vertex] = t0
			mem32[stack + frame.draw + gd.GfxDrawDesc.first_instance] = t0
			mem32[stack + frame.draw + gd.GfxDrawDesc.push_bytes] = t0

			a0 := cmd_p
			addr_stack @a1, frame.draw
			invoke gfx.cmd_draw
			if r0 ~= 0 then
				r0 = 25
				goto .exit
			end

			a0 := cmd_p
			invoke gfx.cmd_end_pass
			a0 := cmd_p
			invoke gfx.cmd_end
			a0 := dev_p
			a1 := cmd_p
			invoke gfx.cmd_submit
			a0 := dev_p
			a1 := cmd_p
			invoke gfx.cmd_wait

			// Readback 8x8 RGBA8 (256 bytes)
			a0 := dev_p
			a1 = mem64[stack + frame.h_col]
			addr_stack @a2, frame.rgba_out
			a3 = 256
			invoke gfx.tex_readback
			if r0 ~= 0 then
				r0 = 26
				goto .exit
			end

			// Verify pixel (0, 0) == RED (0xFF0000FF) -> proves far tri drew & z=0.9 blue tri was Z-rejected!
			addr_stack @a1, frame.rgba_out
			t0 = mem32[a1 + 0]
			movi @t1, 0xFF0000FF
			if t0:32 ~= t1:32 then
				r0 = 27
				goto .exit
			end

			// Verify pixel (4, 4) == GREEN (0xFF00FF00) -> proves near tri (z=0.3) passed Z-test over z=0.7!
			// offset = (4 * 8 + 4) * 4 = 144
			t0 = mem32[a1 + 144]
			movi @t1, 0xFF00FF00
			if t0:32 ~= t1:32 then
				r0 = 28
				goto .exit
			end

			// Compute CRC32C of the 256-byte golden frame and print it
			addr_stack @a0, frame.rgba_out
			a1 = 256
			invoke crc32c.hash
			tmp_s := r0
			a0 := tmp_s
			invoke print_hex32

			// 4. Test C: Adversarial negative, overflow, mismatch, stale-handle & mock dev_init_ops tests
			// C1: Overflow-safe _arena_alloc (size = 0xFFFFFFFFFFFFFFF8 -> GFX_ERR_OOM)
			movi @t0, 0xFFFFFFFFFFFFFFF8
			mem64[stack + frame.bdesc + gd.GfxBufferDesc.size] = t0
			t0 = 0
			mem64[stack + frame.bdesc + gd.GfxBufferDesc.init_data] = t0
			a0 := dev_p
			addr_stack @a1, frame.bdesc
			addr_stack @a2, frame.h_tmp
			invoke gfx.buf_create
			t0 = gd.GFX_ERR_OOM
			if r0 ~= t0 then
				r0 = 40
				goto .exit
			end

			// C2: Overflow-safe tex_create (100000 x 100000 -> GFX_ERR_OUT_OF_RANGE)
			movi @t0, 100000
			mem32[stack + frame.tdesc + gd.GfxTexDesc.width] = t0
			mem32[stack + frame.tdesc + gd.GfxTexDesc.height] = t0
			t0 = gd.GFX_FMT_RGBA8_UNORM
			mem32[stack + frame.tdesc + gd.GfxTexDesc.format] = t0
			a0 := dev_p
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.h_tmp
			invoke gfx.tex_create
			t0 = gd.GFX_ERR_OUT_OF_RANGE
			if r0 ~= t0 then
				r0 = 41
				goto .exit
			end

			// C3: Mismatched depth texture dimensions (4x4 depth + 8x8 color -> GFX_ERR_INVAL)
			t0 = 4
			mem32[stack + frame.tdesc + gd.GfxTexDesc.width] = t0
			mem32[stack + frame.tdesc + gd.GfxTexDesc.height] = t0
			t0 = gd.GFX_FMT_D32_FLOAT
			mem32[stack + frame.tdesc + gd.GfxTexDesc.format] = t0
			a0 := dev_p
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.h_dep_bad
			invoke gfx.tex_create
			if r0 ~= 0 then
				r0 = 42
				goto .exit
			end
			a0 := dev_p
			a1 := cmd_p
			invoke gfx.cmd_begin
			t0 = mem64[stack + frame.h_dep_bad]
			mem64[stack + frame.pass + gd.GfxPassDesc.depth_tex] = t0
			a0 := cmd_p
			addr_stack @a1, frame.pass
			invoke gfx.cmd_begin_pass
			t0 = gd.GFX_ERR_INVAL
			if r0 ~= t0 then
				r0 = 43
				goto .exit
			end

			// C4: cmd_wait(dev, 0) -> GFX_ERR_INVAL
			a0 := dev_p
			a1 = 0
			invoke gfx.cmd_wait
			t0 = gd.GFX_ERR_INVAL
			if r0 ~= t0 then
				r0 = 44
				goto .exit
			end

			// C5: Stale handle rejection on buf_readback & cmd_dispatch
			a0 := dev_p
			a1 = mem64[stack + frame.h_in]
			invoke gfx.buf_destroy
			if r0 ~= 0 then
				r0 = 30
				goto .exit
			end
			a0 := dev_p
			a1 = mem64[stack + frame.h_in]
			addr_stack @a2, frame.out_data
			a3 = 64
			invoke gfx.buf_readback
			t0 = gd.GFX_ERR_BAD_HANDLE
			if r0 ~= t0 then
				r0 = 31
				goto .exit
			end
			a0 := cmd_p
			addr_stack @a1, frame.disp
			invoke gfx.cmd_dispatch
			t0 = gd.GFX_ERR_BAD_HANDLE
			if r0 ~= t0 then
				r0 = 45
				goto .exit
			end

			// C6: Headless swapchain lifecycle + invalid swap_resize(0,0) preserves handle
			t0 = 16
			mem32[stack + frame.scdesc + gd.GfxSwapchainDesc.width] = t0
			mem32[stack + frame.scdesc + gd.GfxSwapchainDesc.height] = t0
			t0 = gd.GFX_FMT_RGBA8_UNORM
			mem32[stack + frame.scdesc + gd.GfxSwapchainDesc.format] = t0
			a0 := dev_p
			addr_stack @a1, frame.sc
			addr_stack @a2, frame.scdesc
			invoke gfx.swap_init
			if r0 ~= 0 then
				r0 = 32
				goto .exit
			end
			addr_stack @a0, frame.sc
			addr_stack @a1, frame.h_sw
			invoke gfx.swap_acquire
			if r0 ~= 0 then
				r0 = 33
				goto .exit
			end
			// swap_resize(0, 0) must fail without destroying sc.cur_tex
			addr_stack @a0, frame.sc
			a1 = 0
			a2 = 0
			invoke gfx.swap_resize
			t0 = gd.GFX_ERR_INVAL
			if r0 ~= t0 then
				r0 = 46
				goto .exit
			end
			addr_stack @a0, frame.sc
			a1 = mem64[stack + frame.h_sw]
			invoke gfx.swap_present
			if r0 ~= 0 then
				r0 = 34
				goto .exit
			end
			// swap_present with bogus handle -> GFX_ERR_BAD_HANDLE
			addr_stack @a0, frame.sc
			a1 = 0x1234
			invoke gfx.swap_present
			t0 = gd.GFX_ERR_BAD_HANDLE
			if r0 ~= t0 then
				r0 = 47
				goto .exit
			end
			addr_stack @a0, frame.sc
			a1 = 32
			a2 = 32
			invoke gfx.swap_resize
			if r0 ~= 0 then
				r0 = 35
				goto .exit
			end
			addr_stack @a0, frame.sc
			invoke gfx.swap_destroy
			if r0 ~= 0 then
				r0 = 36
				goto .exit
			end

			// C7: Mock dev_init_ops failure clears dev.ops & dev.backend_state
			addr.near @t0, mock_fail_init
			mem64[stack + frame.mock_ops + gd.GfxBackendOps.dev_init] = t0
			addr_stack @a0, frame.mock_dev
			addr_stack @a1, frame.ddesc
			addr_stack @a2, frame.mock_ops
			invoke gfx.dev_init_ops
			if r0 == 0 then
				r0 = 48
				goto .exit
			end
			t0 = mem64[stack + frame.mock_dev + gd.GfxDevice.ops]
			if t0 ~= 0 then
				r0 = 49
				goto .exit
			end

			// C8: dev_close clears dev.ops
			a0 := dev_p
			invoke gfx.dev_close
			if r0 ~= 0 then
				r0 = 50
				goto .exit
			end
			t0 = mem64[dev_p + gd.GfxDevice.ops]
			if t0 ~= 0 then
				r0 = 51
				goto .exit
			end
			r0 = 0
		.exit:
		end
		ret
	end

align 16
// Compute shader: v0=gid_x, v1=v0<<2, v2=buf0[v1], v3=3, v4=v2*v3, v5=v4+1016, buf1[v1]=v5, END
g_cs_ops:
	byte shir.SH_OP_MOV_SYS, 0, shir.SH_SYS_GLOBAL_ID_X, 0
	dword 0
	byte shir.SH_OP_SHL_U32_IMM, 1, 0, 0
	dword 2
	byte shir.SH_OP_LOAD_U32, 2, 0, 1
	dword 0
	byte shir.SH_OP_MOV_IMM, 3, 0, 0
	dword 3
	byte shir.SH_OP_MUL_U32, 4, 2, 3
	dword 0
	// Four signed (-1 * 1) products, then four unsigned (1 * 255) products.
	byte shir.SH_OP_MOV_IMM, 6, 0, 0
	dword 0xffffffff
	byte shir.SH_OP_MOV_IMM, 7, 0, 0
	dword 0x01010101
	byte shir.SH_OP_DOT4_I8, 5, 6, 7
	dword 4
	byte shir.SH_OP_DOT4_U8, 5, 7, 6
	dword 5
	byte shir.SH_OP_STORE_U32, 1, 1, 5
	dword 0
	byte shir.SH_OP_END, 0, 0, 0
	dword 0

// Vertex shader: copy IN_POS_X..W -> v0..v3, IN_COL_X..W -> v4..v7, END
g_vs_ops:
	byte shir.SH_OP_MOV_SYS, 0, shir.SH_SYS_IN_POS_X, 0
	dword 0
	byte shir.SH_OP_MOV_SYS, 1, shir.SH_SYS_IN_POS_Y, 0
	dword 0
	byte shir.SH_OP_MOV_SYS, 2, shir.SH_SYS_IN_POS_Z, 0
	dword 0
	byte shir.SH_OP_MOV_SYS, 3, shir.SH_SYS_IN_POS_W, 0
	dword 0
	byte shir.SH_OP_MOV_SYS, 4, shir.SH_SYS_IN_COL_X, 0
	dword 0
	byte shir.SH_OP_MOV_SYS, 5, shir.SH_SYS_IN_COL_Y, 0
	dword 0
	byte shir.SH_OP_MOV_SYS, 6, shir.SH_SYS_IN_COL_Z, 0
	dword 0
	byte shir.SH_OP_MOV_SYS, 7, shir.SH_SYS_IN_COL_W, 0
	dword 0
	byte shir.SH_OP_END, 0, 0, 0
	dword 0

// Fragment shader: BARY_F slot 0..3 -> v0..v3, END
g_fs_ops:
	byte shir.SH_OP_BARY_F, 0, 0, 0
	dword 0
	byte shir.SH_OP_BARY_F, 1, 1, 0
	dword 0
	byte shir.SH_OP_BARY_F, 2, 2, 0
	dword 0
	byte shir.SH_OP_BARY_F, 3, 3, 0
	dword 0
	byte shir.SH_OP_END, 0, 0, 0
	dword 0

align 16
// 9 vertices (3 triangles), 32 bytes each: pos(x,y,z,w) + col(r,g,b,a)
// IEEE-754 hex: 0.0=0x00000000, 1.0=0x3F800000, -1.0=0xBF800000, 3.0=0x40400000,
//               0.5=0x3F000000, -0.5=0xBF000000, 0.7=0x3F333333, 0.3=0x3E99999A, 0.9=0x3F666666
g_verts:
	// Triangle 0 (far, z=0.7, RED): fullscreen (-1,-1), (3,-1), (-1,3)
	dword 0xBF800000, 0xBF800000, 0x3F333333, 0x3F800000, 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	dword 0x40400000, 0xBF800000, 0x3F333333, 0x3F800000, 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	dword 0xBF800000, 0x40400000, 0x3F333333, 0x3F800000, 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	// Triangle 1 (near, z=0.3, GREEN): center (-0.5,-0.5), (0.5,-0.5), (0.0,0.5)
	dword 0xBF000000, 0xBF000000, 0x3E99999A, 0x3F800000, 0x00000000, 0x3F800000, 0x00000000, 0x3F800000
	dword 0x3F000000, 0xBF000000, 0x3E99999A, 0x3F800000, 0x00000000, 0x3F800000, 0x00000000, 0x3F800000
	dword 0x00000000, 0x3F000000, 0x3E99999A, 0x3F800000, 0x00000000, 0x3F800000, 0x00000000, 0x3F800000
	// Triangle 2 (behind far, z=0.9, BLUE): fullscreen — MUST be Z-rejected!
	dword 0xBF800000, 0xBF800000, 0x3F666666, 0x3F800000, 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0x40400000, 0xBF800000, 0x3F666666, 0x3F800000, 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0xBF800000, 0x40400000, 0x3F666666, 0x3F800000, 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	// Triangle 3 (behind-camera w=-1.0, WHITE): MUST be rejected!
	dword 0xBF800000, 0xBF800000, 0x3E000000, 0xBF800000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	dword 0x40400000, 0xBF800000, 0x3E000000, 0xBF800000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	dword 0xBF800000, 0x40400000, 0x3E000000, 0xBF800000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	// Triangle 4 (NaN vertex, WHITE): MUST be safely rejected!
	dword 0x7FC00000, 0xBF800000, 0x3E000000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	dword 0x40400000, 0xBF800000, 0x3E000000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	dword 0xBF800000, 0x40400000, 0x3E000000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000

align host.PAGE_SIZE
text_end:
g_arena = text_end
mem_end = text_end + 65536
emit host.footer
EOF

"$KY" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
CRC_X64="$(run_x64 "$TMP/test_x64")"
echo "  sysv_x64 golden frame CRC32C = 0x$CRC_X64"

"$KY" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
CRC_A64="$(run_a64 "$TMP/test_a64")"
echo "  aapcs64  golden frame CRC32C = 0x$CRC_A64"

if [ -z "$CRC_X64" ] || [ "$CRC_X64" != "$CRC_A64" ]; then
	echo "FAIL: golden frame CRC32C mismatch between sysv_x64 (0x$CRC_X64) and aapcs64 (0x$CRC_A64)!"
	exit 1
fi
echo "PASS: Dual-arch headless compute + triangle rasterization + Z-buffer + tex_readback + bit-identical CRC32C (0x$CRC_X64)!"
