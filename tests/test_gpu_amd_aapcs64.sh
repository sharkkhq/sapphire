#!/usr/bin/env bash
# tests/test_gpu_amd_aapcs64.sh — Issue #220 Part B: Dual-Arch (sysv_x64 + aapcs64) AMD DRM / PM4 Verification Suite
# Proves:
#   1. Zero-byte-on-import & standalone zero-harness proof (--check-unemitted --std-pin --pin-safe --lint --fmt)
#      across all 6 AMD DRM/PM4 modules + both RDNA2/RDNA3 backend selectors on sysv_x64 & aapcs64
#   2. Dual-arch runtime execution (native x86-64 + qemu-aarch64) exercising:
#      - DRM/AMDGPU struct/ioctl layouts, negative-path guards, slab_sync_host, and fill_ops vtable
#      - Compute PM4 command buffer emission (dispatch, barrier, write32/64, timestamp, pad_align) + pm4_verify
#      - 3D GFX PM4 command buffer emission (tex_write_desc, begin_pass w/ CP-DMA clears & depth,
#        set_viewport w/ non-zero origin, bind_*, draw_fast, barrier_indirect, draw_indirect, end_pass) + pm4_verify
#   3. 100% bit-identical PM4 command buffers & T#/S# texture descriptors between sysv_x64 and aapcs64!
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_gpu_amd_aapcs64.XXXXXX 2>/dev/null || mktemp -d /tmp/test_gpu_amd_aapcs64.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODS=(
	"std/gpu/amd/pm4.hydro"
	"std/gpu/drm/amdgpu_rt.asm"
	"std/gpu/amd/cmd.hydro"
	"std/gpu/amd/gfx.hydro"
	"std/gpu/amd/cmd_gfx.hydro"
	"std/gpu/backend/amd_drm.asm"
	"std/gpu/backend_gpuamd_rdna2.asm"
	"std/gpu/backend_gpuamd_rdna3.asm"
)

echo "=== 1. Standalone Zero-Harness Proof & 0-Byte Import (sysv_x64 + aapcs64) ==="
for mod in "${MODS[@]}"; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt "$mod" >/dev/null
	cat > "$TMP/zero.asm" <<EOF
import "$mod" as m
EOF
	for tgt in sysv_x64 aapcs64; do
		"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero.bin"
		sz="$(wc -c < "$TMP/zero.bin" | tr -d ' ')"
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: $mod emitted $sz bytes on import ($tgt)"
			exit 1
		fi
	done
	echo "  PASS: $mod (0B import + pin-safe contracts/lint/fmt on sysv_x64 & aapcs64)"
done

echo "=== 2. Dual-Arch PM4 Compute + 3D GFX + pm4_verify Bit-Identity Test ==="
cat > "$TMP/amd_dual.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/abi/drm.asm" as drm
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.hydro" as gmem
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx
import "std/gpu/amd/pm4_verify.hydro" as pm4v
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu
import "std/gpu/backend.asm" as gpu

assert amdgpu.AmdgpuDevice.SIZE == 160
assert gpu.GpuDevice_SIZE == 216
assert drm.DrmAmdgpuGemCreateIn.SIZE == 32
assert drm.DrmAmdgpuCsIn.SIZE == 24
assert drm.DrmAmdgpuWaitCsIn.SIZE == 32
assert drm.DRM_IOCTL_AMDGPU_GEM_CREATE == 0xc0206440
assert drm.DRM_IOCTL_AMDGPU_CS == 0xc0186444
assert drm.DRM_IOCTL_AMDGPU_WAIT_CS == 0xc0206449

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

// exit_err(code)
exit_err:
	do
		let a0 @ abi.arg0
		invoke linux.exit
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let cs_bytes @ abi.s0, gfx_bytes @ abi.s1, mmu_p @ abi.s2, cb_p @ abi.s3, mode @ abi.s4

		// 1. Negative-path & vtable tests on backend/amd_drm + drm/amdgpu_rt
		a0 = 0
		invoke gpu.dev_open
		t0 = gt.GPU_ERR_INVALID
		if res ~= t0 then
			a0 = 10
			invoke exit_err
		end

		addr.near @a0, g_dev
		addr.near @a1, bad_path
		invoke gpu.dev_open_path
		t0 = gt.GPU_ERR_NO_DEVICE
		if res ~= t0 then
			a0 = 11
			invoke exit_err
		end

		addr.near @a0, g_dev
		addr.near @a1, g_slab
		a2 = 0
		a3 = 64
		invoke gpu.slab_sync_host
		if res ~= 0 then
			a0 = 12
			invoke exit_err
		end

		addr.near @a0, g_ops
		invoke gpu.fill_ops
		if res ~= 0 then
			a0 = 13
			invoke exit_err
		end
		addr.near @t1, g_ops
		t0 = mem64[t1 + gt.GpuBackendOps.fn_dev_open]
		if t0 == 0 then
			a0 = 14
			invoke exit_err
		end
		t0 = mem64[t1 + gt.GpuBackendOps.fn_submit]
		if t0 == 0 then
			a0 = 15
			invoke exit_err
		end
		t0 = mem64[t1 + gt.GpuBackendOps.fn_poll]
		if t0 == 0 then
			a0 = 16
			invoke exit_err
		end

		// 2. Build synthetic virtual MMU table matching real 64 KiB-aligned GPU VAs
		addr.near @mmu_p, g_mmu
		a0 := mmu_p
		addr.near @a1, g_mmu_ents
		a2 = 16
		invoke pm4v.mmu_init
		if res ~= 0 then
			a0 = 20
			invoke exit_err
		end
		// Map CS IB (0x10000000, 64 KiB), GFX IB (0x10020000, 64 KiB),
		// Shaders (0x10040000, 64 KiB), Color RT (0x10100000, 16 MiB),
		// Depth RT (0x11100000, 16 MiB), VB/IB/Unif/Tex/Ind (0x12100000, 1 MiB)
		a0 := mmu_p
		movi @a1, 0x10000000
		movi @a2, 0x10000
		invoke pm4v.mmu_map
		a0 := mmu_p
		movi @a1, 0x10020000
		movi @a2, 0x10000
		invoke pm4v.mmu_map
		a0 := mmu_p
		movi @a1, 0x10040000
		movi @a2, 0x10000
		invoke pm4v.mmu_map
		a0 := mmu_p
		movi @a1, 0x10100000
		movi @a2, 0x1000000
		invoke pm4v.mmu_map
		a0 := mmu_p
		movi @a1, 0x11100000
		movi @a2, 0x1000000
		invoke pm4v.mmu_map
		a0 := mmu_p
		movi @a1, 0x12100000
		movi @a2, 0x100000
		invoke pm4v.mmu_map

		// 3. Emit Compute PM4 command stream via gpu.cmd_*
		addr.near @t1, g_ib_buf
		movi @t0, 0x10000000
		mem64[t1 + gt.GpuBuffer.gpu_va] = t0
		addr.near @t0, g_cs_ib
		mem64[t1 + gt.GpuBuffer.cpu_va] = t0
		movi @t0, 8192
		mem64[t1 + gt.GpuBuffer.size] = t0

		addr.near @cb_p, g_cb
		a0 := cb_p
		addr.near @a1, g_ib_buf
		invoke gpu.cmd_begin
		if res ~= 0 then
			a0 = 30
			invoke exit_err
		end

		// Populate synthetic compute pipeline
		addr.near @t1, g_pipe
		movi @t0, 0x10040000
		mem64[t1 + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va] = t0
		t0:32 = 32
		mem32[t1 + gt.GpuPipeline.full_regs] = t0:32
		t0:32 = 4
		mem32[t1 + gt.GpuPipeline.const_vec4s] = t0:32
		t0:32 = 64
		mem32[t1 + gt.GpuPipeline.local_x] = t0:32
		t0:32 = 1
		mem32[t1 + gt.GpuPipeline.local_y] = t0:32
		mem32[t1 + gt.GpuPipeline.local_z] = t0:32

		// Populate GpuDispatch
		addr.near @t1, g_disp
		addr.near @t0, g_pipe
		mem64[t1 + gt.GpuDispatch.pipeline_ptr] = t0
		t0:32 = 16
		mem32[t1 + gt.GpuDispatch.grid_x] = t0:32
		t0:32 = 4
		mem32[t1 + gt.GpuDispatch.grid_y] = t0:32
		t0:32 = 1
		mem32[t1 + gt.GpuDispatch.grid_z] = t0:32
		movi @t0, 0x12100000
		mem64[t1 + gt.GpuDispatch.buf_va + 0] = t0
		movi @t0, 0x12101000
		mem64[t1 + gt.GpuDispatch.buf_va + 8] = t0
		movi @t0, 0xdeadbeef
		mem32[t1 + gt.GpuDispatch.uniforms + 0] = t0:32
		t0:32 = 2
		mem32[t1 + gt.GpuDispatch.num_uniforms] = t0:32
		t0:32 = 0
		mem32[t1 + gt.GpuDispatch.flags] = t0:32

		a0 := cb_p
		addr.near @a1, g_disp
		invoke gpu.cmd_dispatch
		if res ~= 0 then
			a0 = 31
			invoke exit_err
		end
		a0 := cb_p
		a1 = gt.GPU_BARRIER_ALL
		invoke gpu.cmd_barrier
		if res ~= 0 then
			a0 = 32
			invoke exit_err
		end
		a0 := cb_p
		movi @a1, 0x12102000
		movi @a2:32, 0x12345678
		invoke gpu.cmd_write32
		if res ~= 0 then
			a0 = 33
			invoke exit_err
		end
		a0 := cb_p
		movi @a1, 0x12102008
		movi @a2, 0x0102030405060708
		invoke gpu.cmd_write64
		if res ~= 0 then
			a0 = 34
			invoke exit_err
		end
		a0 := cb_p
		movi @a1, 0x12102010
		invoke gpu.cmd_timestamp
		if res ~= 0 then
			a0 = 35
			invoke exit_err
		end
		a0 := cb_p
		invoke gpu.cmd_end
		if res ~= 0 then
			a0 = 36
			invoke exit_err
		end
		cs_bytes = mem64[cb_p + gt.GpuCmdBuf.cursor_bytes]
		if cs_bytes == 0 then
			a0 = 37
			invoke exit_err
		end

		// Verify compute IB with pm4_verify
		addr.near @t1, g_vdesc
		addr.near @t0, g_cs_ib
		mem64[t1 + pm4v.Pm4VerifyDesc.ib_cpu_va] = t0
		movi @t0, 0x10000000
		mem64[t1 + pm4v.Pm4VerifyDesc.ib_gpu_va] = t0
		mem64[t1 + pm4v.Pm4VerifyDesc.ib_bytes] = cs_bytes
		t0:32 = pm4v.QUEUE_COMPUTE
		mem32[t1 + pm4v.Pm4VerifyDesc.queue] = t0:32
		t0:32 = 0
		mem32[t1 + pm4v.Pm4VerifyDesc.flags] = t0:32
		a0 := mmu_p
		addr.near @a1, g_vdesc
		addr.near @a2, g_verr
		invoke pm4v.verify_ib
		if res ~= 0 then
			a0 = 38
			invoke exit_err
		end

		// 4. Emit T#/S# texture descriptor + 3D GFX PM4 command stream
		addr.near @t1, g_tex_desc
		movi @t0, 0x12104000
		mem64[t1 + gt.GpuTexDesc.gpu_va] = t0
		movi @t0:32, 16384
		mem32[t1 + gt.GpuTexDesc.width] = t0:32
		t0:32 = 128
		mem32[t1 + gt.GpuTexDesc.height] = t0:32
		t0:32 = gt.GPU_TEX_FILTER_LINEAR
		mem32[t1 + gt.GpuTexDesc.filter] = t0:32
		mode = 0
		while mode <=u gt.GPU_TEX_WRAP_BORDER do
			addr.near @a0, g_tex_slot
			addr.near @a1, g_tex_desc
			mem32[a1 + gt.GpuTexDesc.wrap] = mode:32
			invoke gpu.tex_write_desc
			if res ~= 0 then
				a0 = 40
				invoke exit_err
			end
			addr.near @a0, g_tex_slot
			addr.near @a1, sampler_words
			t0:32 = mem32[a0 + 32]
			t1:32 = mem32[a1 + mode * 4]
			if t0:32 ~= t1:32 then
				a0 = 58
				invoke exit_err
			end
			t0:32 = mem32[a0 + 16]
			movi @t1:32, 16383
			if t0:32 ~= t1:32 then
				a0 = 61
				invoke exit_err
			end
			t0:32 = mem32[a0 + 44]
			if t0:32 ~= 0 then
				a0 = 59
				invoke exit_err
			end
			mode += 1
		end
		addr.near @a1, g_tex_desc
		mem32[a1 + gt.GpuTexDesc.wrap] = mode:32
		invoke gpu.tex_write_desc
		if res == 0 then
			a0 = 60
			invoke exit_err
		end

		mode = gt.GPU_IDX_U32
		.record_gfx:

		addr.near @t1, g_ib_buf
		movi @t0, 0x10020000
		mem64[t1 + gt.GpuBuffer.gpu_va] = t0
		addr.near @t0, g_gfx_ib
		mem64[t1 + gt.GpuBuffer.cpu_va] = t0
		movi @t0, 8192
		mem64[t1 + gt.GpuBuffer.size] = t0

		a0 := cb_p
		addr.near @a1, g_ib_buf
		invoke gpu.cmd_begin
		if res ~= 0 then
			a0 = 41
			invoke exit_err
		end

		// Populate GpuRenderPass (exact layout parity with AmdGfxDrawDesc)
		addr.near @t1, g_pass
		movi @t0, 0x10100000
		mem64[t1 + agfx.AmdGfxDrawDesc.color_gpu_va] = t0
		t0:32 = 1920
		mem32[t1 + agfx.AmdGfxDrawDesc.width] = t0:32
		t0:32 = 1080
		mem32[t1 + agfx.AmdGfxDrawDesc.height] = t0:32
		movi @t0, 0x11100000
		mem64[t1 + agfx.AmdGfxDrawDesc.depth_gpu_va] = t0
		movi @t0, 0x10040100
		mem64[t1 + agfx.AmdGfxDrawDesc.vs_gpu_va] = t0
		t0:32 = 24
		mem32[t1 + agfx.AmdGfxDrawDesc.vs_vgprs] = t0:32
		t0:32 = 2
		mem32[t1 + agfx.AmdGfxDrawDesc.vs_num_params] = t0:32
		movi @t0, 0x12106000
		mem64[t1 + agfx.AmdGfxDrawDesc.vs_unif_gpu_va] = t0
		movi @t0, 0x10040400
		mem64[t1 + agfx.AmdGfxDrawDesc.fs_gpu_va] = t0
		t0:32 = 24
		mem32[t1 + agfx.AmdGfxDrawDesc.fs_vgprs] = t0:32
		t0:32 = gt.GPU_CULL_BACK
		mem32[t1 + agfx.AmdGfxDrawDesc.cull_mode] = t0:32
		movi @t0, 0x12107000
		mem64[t1 + agfx.AmdGfxDrawDesc.fs_unif_gpu_va] = t0
		movi @t0, 0x12108000
		mem64[t1 + agfx.AmdGfxDrawDesc.vb_gpu_va] = t0
		t0:32 = 48
		mem32[t1 + agfx.AmdGfxDrawDesc.vb_stride] = t0:32
		t0:32 = 0
		mem32[t1 + agfx.AmdGfxDrawDesc.color_swap] = t0:32
		movi @t0, 0x12109000
		mem64[t1 + agfx.AmdGfxDrawDesc.fs_tex_table_gpu_va] = t0
		movi @t0, 0x1210a000
		mem64[t1 + agfx.AmdGfxDrawDesc.idx_gpu_va] = t0
		mem32[t1 + agfx.AmdGfxDrawDesc.idx_type] = mode:32
		movi @t0:32, agfx.AMD_GFX_DRAW_CLEAR_COLOR | agfx.AMD_GFX_DRAW_CLEAR_DEPTH | agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_BLEND_ALPHA | agfx.AMD_GFX_DRAW_REVZ | agfx.AMD_GFX_DRAW_PS_MULTI_BUF
		mem32[t1 + agfx.AmdGfxDrawDesc.draw_flags] = t0:32
		movi @t0:32, 0xff112233
		mem32[t1 + agfx.AmdGfxDrawDesc.clear_color] = t0:32
		t0:32 = 0
		mem32[t1 + agfx.AmdGfxDrawDesc.clear_depth] = t0:32

		a0 := cb_p
		addr.near @a1, g_pass
		invoke gpu.cmd_begin_pass
		if res ~= 0 then
			a0 = 42
			invoke exit_err
		end

		// Viewport with non-zero origin to exercise _u32_half_f32
		addr.near @t1, g_vp
		t0:32 = 17
		mem32[t1 + agfx.AmdGfxViewport.x] = t0:32
		t0:32 = 31
		mem32[t1 + agfx.AmdGfxViewport.y] = t0:32
		t0:32 = 1280
		mem32[t1 + agfx.AmdGfxViewport.w] = t0:32
		t0:32 = 720
		mem32[t1 + agfx.AmdGfxViewport.h] = t0:32
		a0 := cb_p
		addr.near @a1, g_vp
		invoke gpu.cmd_set_viewport
		if res ~= 0 then
			a0 = 43
			invoke exit_err
		end

		a0 := cb_p
		movi @a1, 0x1210a000
		if mode == gt.GPU_IDX_U8 then
			a1 += 1
		end
		a2 = 1024
		invoke gpu.cmd_bind_index_buf
		if res ~= 0 then
			a0 = 44
			invoke exit_err
		end

		a0 := cb_p
		movi @a1, 0x12108000
		a2 = 48
		invoke gpu.cmd_bind_vs_vb
		if res ~= 0 then
			a0 = 45
			invoke exit_err
		end

		a0 := cb_p
		movi @a1, 0x12109000
		invoke gpu.cmd_bind_fs_tex
		if res ~= 0 then
			a0 = 46
			invoke exit_err
		end

		a0 := cb_p
		a1 = 1
		movi @a2, 0x1210b000
		invoke gpu.cmd_bind_vs_buf
		if res ~= 0 then
			a0 = 47
			invoke exit_err
		end

		a0 := cb_p
		a1 = 2
		movi @a2, 0x1210c000
		invoke gpu.cmd_bind_fs_buf
		if res ~= 0 then
			a0 = 48
			invoke exit_err
		end

		// Indexed fast draw + non-indexed fast draw
		a0 := cb_p
		movi @a1, 0x12106040
		movi @a2, 0x12107040
		a3 = 36
		movi @a4, 0x1210a000
		if mode == gt.GPU_IDX_U8 then
			// Odd address with exactly 33 bytes left in the mapping.
			movi @a4, 0x121fffdf
			a3 = 33
		end
		invoke gpu.cmd_draw_fast
		if res ~= 0 then
			a0 = 49
			invoke exit_err
		end

		a0 := cb_p
		movi @a1, 0x12106080
		a2 = 0
		a3 = 6
		a4 = 0
		invoke gpu.cmd_draw_fast
		if res ~= 0 then
			a0 = 50
			invoke exit_err
		end

		a0 := cb_p
		invoke gpu.cmd_barrier_indirect
		if res ~= 0 then
			a0 = 51
			invoke exit_err
		end

		a0 := cb_p
		movi @a1, 0x12106100
		movi @a2, 0x1210d000
		a3 = 64
		invoke gpu.cmd_draw_indirect
		if res ~= 0 then
			a0 = 52
			invoke exit_err
		end

		a0 := cb_p
		movi @a1, 0x1210e000
		invoke gpu.cmd_gfx_timestamp
		if res ~= 0 then
			a0 = 53
			invoke exit_err
		end

		a0 := cb_p
		movi @a1, 0x1210e008
		invoke gpu.cmd_end_pass
		if res ~= 0 then
			a0 = 54
			invoke exit_err
		end

		a0 := cb_p
		invoke gpu.cmd_end
		if res ~= 0 then
			a0 = 55
			invoke exit_err
		end

		gfx_bytes = mem64[cb_p + gt.GpuCmdBuf.cursor_bytes]
		if gfx_bytes == 0 then
			a0 = 56
			invoke exit_err
		end

		// Verify GFX IB with pm4_verify
		addr.near @t1, g_vdesc
		addr.near @t0, g_gfx_ib
		mem64[t1 + pm4v.Pm4VerifyDesc.ib_cpu_va] = t0
		movi @t0, 0x10020000
		mem64[t1 + pm4v.Pm4VerifyDesc.ib_gpu_va] = t0
		mem64[t1 + pm4v.Pm4VerifyDesc.ib_bytes] = gfx_bytes
		t0:32 = pm4v.QUEUE_GFX
		mem32[t1 + pm4v.Pm4VerifyDesc.queue] = t0:32
		t0:32 = 0
		mem32[t1 + pm4v.Pm4VerifyDesc.flags] = t0:32
		a0 := mmu_p
		addr.near @a1, g_vdesc
		addr.near @a2, g_verr
		invoke pm4v.verify_ib
		if res ~= 0 then
			a0 = 57
			invoke exit_err
		end

		// 5. Write [tex_slot(48B) || cs_ib(cs_bytes) || gfx_ib(gfx_bytes)] to stdout
		a0 = 1
		addr.near @a1, g_tex_slot
		a2 = agfx.AmdGfxTexSlot.SIZE
		invoke linux.write_all
		a0 = 1
		addr.near @a1, g_cs_ib
		a2 := cs_bytes
		invoke linux.write_all
		a0 = 1
		addr.near @a1, g_gfx_ib
		a2 := gfx_bytes
		invoke linux.write_all
		if mode == gt.GPU_IDX_U32 then
			mode = gt.GPU_IDX_U8
			goto .record_gfx
		end

		a0 = 0
		invoke linux.exit
	end

emit mem.text
emit linux.text
emit gmem.text
emit pm4v.text
emit gpu.core
emit gpu.compute
emit gpu.text
emit gpu.gfx

align 4
sampler_words:
	dword 0x10000000, 0x10000092, 0x10000049, 0x100001b6
bad_path:
	byte "/nonexistent/dri/renderD999", 0

align 4096
_text_end:

region bss, nobits, align=4096
g_dev:      reserve u8[gpu.GpuDevice_SIZE]
g_slab:     reserve u8[gt.GpuSlab.SIZE]
g_ops:      reserve u8[gt.GpuBackendOps.SIZE]
g_mmu:      reserve u8[pm4v.Pm4MmuTable.SIZE]
g_mmu_ents: reserve u8[pm4v.Pm4MmuEntry.SIZE * 16]
g_ib_buf:   reserve u8[gt.GpuBuffer.SIZE]
g_cb:       reserve u8[gt.GpuCmdBuf.SIZE]
g_pipe:     reserve u8[gt.GpuPipeline.SIZE]
g_disp:     reserve u8[gt.GpuDispatch.SIZE]
g_tex_desc: reserve u8[gt.GpuTexDesc.SIZE]
g_tex_slot: reserve u8[agfx.AmdGfxTexSlot.SIZE]
g_pass:     reserve u8[agfx.AmdGfxDrawDesc.SIZE]
g_vp:       reserve u8[agfx.AmdGfxViewport.SIZE]
g_vdesc:    reserve u8[pm4v.Pm4VerifyDesc.SIZE]
g_verr:     reserve u8[pm4v.Pm4VerifyError.SIZE]
align 16
g_cs_ib:    reserve u8[8192]
g_gfx_ib:   reserve u8[8192]
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 --gpu amd_rdna2 "$TMP/amd_dual.asm" -o "$TMP/amd_x64"
"$SAPPHIRE" build --target aapcs64  --gpu amd_rdna2 "$TMP/amd_dual.asm" -o "$TMP/amd_a64"
chmod +x "$TMP/amd_x64" "$TMP/amd_a64"

run_x64 "$TMP/amd_x64" > "$TMP/out_x64.bin"
run_a64 "$TMP/amd_a64" > "$TMP/out_a64.bin"

sz_x64="$(wc -c < "$TMP/out_x64.bin" | tr -d ' ')"
sz_a64="$(wc -c < "$TMP/out_a64.bin" | tr -d ' ')"
if [ "$sz_x64" -lt 256 ]; then
	echo "FAIL: output unexpectedly small ($sz_x64 bytes)"
	exit 1
fi
cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
echo "  PASS: sysv_x64 ($sz_x64 B) and aapcs64 ($sz_a64 B) emitted 100% BIT-IDENTICAL PM4 streams & T#/S# descriptors (pm4_verify OK on both!)"

echo "ALL AMD DRM / PM4 DUAL-ARCH (sysv_x64 + aapcs64) TESTS PASSED!"
