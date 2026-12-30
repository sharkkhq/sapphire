#!/usr/bin/env bash
# tests/test_std_gpu_gfx_6abi.sh — 6-ABI, Win64, Linux WSI, Darwin x64 Metal, and MRT/R32_UINT + D32F Verification Suite
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
source "$(dirname "$0")/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_gpu_gfx_6abi.XXXXXX 2>/dev/null || mktemp -d /tmp/test_gpu_gfx_6abi.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_MODS=(
	"std/gpu/vk/rt.hydro"
	"std/gpu/spirv_emit.hydro"
	"std/gpu/vk/win32.asm"
	"std/gpu/d3d12/rt.hydro"
	"std/gpu/d3d12/win32.asm"
	"std/gpu/vk/linux.asm"
	"std/gpu/apple/metal_rt.asm"
	"std/gpu/apple/metal_gfx.asm"
	"std/gpu/backend_gpuapple_msl_abidarwin_x64.asm"
	"std/gpu/types.asm"
	"std/gpu/amd/gfx.hydro"
	"std/gpu/adreno/gfx.hydro"
	"std/gpu/intel/gfx.hydro"
)

echo "=== 1. Static pin-safety grep (ZERO abi.s5 / r15 / x28 in code) ==="
for mod in "${ALL_MODS[@]}"; do
	if sed 's://.*::' "$mod" | grep -En '\b(abi\.s5|r15|r15d|r15w|r15b|x28|w28)\b'; then
		echo "FAIL: forbidden pinned register reference found in $mod"
		exit 1
	fi
done
echo "PASS: ZERO abi.s5 / r15 / x28 references across all 13 modules"

echo "=== 2. Zero-byte-on-import checks across required ABIs ==="
check_zero() {
	local mod="$1"
	shift
	cat > "$TMP/zero.asm" <<EOF
import "$mod" as m
EOF
	for tgt in "$@"; do
		"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero.bin"
		local sz
		sz="$(wc -c < "$TMP/zero.bin" | tr -d ' ')"
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: $mod emitted $sz bytes on import ($tgt)"
			exit 1
		fi
	done
}

check_zero "std/gpu/vk/rt.hydro"      sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64
check_zero "std/gpu/spirv_emit.hydro" sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64
check_zero "std/gpu/vk/win32.asm"   win64_x64 win64_a64
check_zero "std/gpu/d3d12/rt.hydro"   win64_x64 win64_a64
check_zero "std/gpu/d3d12/win32.asm" win64_x64 win64_a64
check_zero "std/gpu/vk/linux.asm"   sysv_x64 aapcs64
check_zero "std/gpu/apple/metal_rt.asm"  darwin_a64 darwin_x64
check_zero "std/gpu/apple/metal_gfx.asm" darwin_a64 darwin_x64
check_zero "std/gpu/backend_gpuapple_msl_abidarwin_x64.asm" darwin_x64
check_zero "std/gpu/types.asm"      sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64
check_zero "std/gpu/amd/gfx.hydro"    sysv_x64
check_zero "std/gpu/adreno/gfx.hydro" aapcs64
check_zero "std/gpu/intel/gfx.hydro"  sysv_x64 aapcs64
echo "PASS: all 13 modules emit 0 bytes on import across all required ABIs"

echo "=== 3. Static contract & pin-safe proofs across ALL required ABIs ==="
# 3a. 6-ABI Layer 1: vk_rt + spirv_emit
cat > "$TMP/chk_6abi.asm" <<'EOF'
import "std/gpu/vk/rt.hydro" as vkrt
import "std/gpu/spirv_emit.hydro" as spve
emit vkrt.text
emit spve.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts --pin-safe "$TMP/chk_6abi.asm" >/dev/null
echo "PASS: vk_rt + spirv_emit -> 13/13 PROVEN across all 6 ABIs (0 findings)"

# 3b. Win64 x64 + Win64 a64: vk_win32, d3d12_rt, d3d12_win32
cat > "$TMP/chk_win64_vk.asm" <<'EOF'
import "std/gpu/vk/rt.hydro" as vkrt
import "std/gpu/vk/win32.asm" as vkw
emit vkrt.text
emit vkw.text
emit vkw.iat
emit vkw.idt
emit vkw.rdata
EOF
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --pin-safe "$TMP/chk_win64_vk.asm" >/dev/null

cat > "$TMP/chk_win64_d12.asm" <<'EOF'
import "std/gpu/d3d12/rt.hydro" as d12rt
import "std/gpu/d3d12/win32.asm" as d12w
emit d12rt.text
emit d12w.text
emit d12w.iat
emit d12w.idt
emit d12w.rdata
EOF
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --pin-safe "$TMP/chk_win64_d12.asm" >/dev/null
echo "PASS: vk_win32 + d3d12_rt + d3d12_win32 -> PROVEN on win64_x64 & win64_a64 (0 findings)"

# 3c. Linux sysv_x64 + aapcs64: vk_linux
cat > "$TMP/chk_vk_linux.asm" <<'EOF'
import "std/gpu/vk/linux.asm" as vkl
emit vkl.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --pin-safe "$TMP/chk_vk_linux.asm" >/dev/null
cat > "$TMP/chk_vk_linux_pin.asm" <<'EOF'
import "std/gpu/vk/linux.asm" as vkl
pin rt @ sysv_x64:r15, aapcs64:x28
emit vkl.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/chk_vk_linux_pin.asm" >/dev/null
echo "PASS: vk_linux -> 4/4 PROVEN on sysv_x64 & aapcs64 under pin-safe (0 findings)"

# 3d. Darwin a64 + x64: metal_rt + metal_gfx + backend_gpuapple_msl_abidarwin_x64
cat > "$TMP/chk_metal.asm" <<'EOF'
import "std/gpu/apple/msl.hydro" as msl
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as mgfx
emit msl.text
emit mtl.text
emit mtl.lower_text
emit mgfx.text
EOF
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --pin-safe "$TMP/chk_metal.asm" >/dev/null

cat > "$TMP/chk_metal_be_x64.asm" <<'EOF'
import "std/gpu/backend.asm" as gpu
emit gpu.core
emit gpu.compute
emit gpu.text
emit gpu.gfx
EOF
"$SAPPHIRE" check --target darwin_x64 --gpu apple_msl --contracts --pin-safe "$TMP/chk_metal_be_x64.asm" >/dev/null
echo "PASS: metal_rt + metal_gfx (darwin_a64 & darwin_x64) + backend_gpuapple_msl_abidarwin_x64 -> PROVEN (0 findings)"

# 3e. GPU gfx backends: amd/gfx, adreno/gfx, intel/gfx
cat > "$TMP/chk_amd.asm" <<'EOF'
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx
emit apm4.text
emit agfx.text
EOF
"$SAPPHIRE" check --target sysv_x64 --contracts --pin-safe "$TMP/chk_amd.asm" >/dev/null

cat > "$TMP/chk_adreno.asm" <<'EOF'
import "std/gpu/adreno/pm4.hydro" as pm4
import "std/gpu/adreno/gfx.hydro" as gfx
emit pm4.text
emit gfx.text
EOF
"$SAPPHIRE" check --target aapcs64 --contracts --pin-safe "$TMP/chk_adreno.asm" >/dev/null

cat > "$TMP/chk_intel.asm" <<'EOF'
import "std/gpu/intel/cmd.hydro" as icmd
import "std/gpu/intel/gfx.hydro" as igfx
emit icmd.text
emit igfx.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --pin-safe "$TMP/chk_intel.asm" >/dev/null
cat > "$TMP/chk_intel_pin.asm" <<'EOF'
import "std/gpu/intel/cmd.hydro" as icmd
import "std/gpu/intel/gfx.hydro" as igfx
pin rt @ sysv_x64:r15, aapcs64:x28
emit icmd.text
emit igfx.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/chk_intel_pin.asm" >/dev/null
echo "PASS: amd/gfx + adreno/gfx + intel/gfx -> PROVEN under --pin-safe (0 findings)"

echo "=== 4. Dual-arch runtime test: spirv_emit + vk_rt + vk_linux + intel/gfx (R32_UINT & D32F) ==="
cat > "$TMP/rt_dual.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/abi/vulkan.asm" as vk
import "std/gpu/vk/rt.hydro" as vkrt
import "std/gpu/spirv_spec.asm" as spv
import "std/gpu/spirv_emit.hydro" as spve
import "std/gpu/vk/linux.asm" as vkl
import "std/gpu/types.asm" as gt
import "std/gpu/intel/mi_regs.asm" as mi
import "std/gpu/intel/cmd.hydro" as icmd
import "std/gpu/intel/gfx.hydro" as igfx

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

emit vkrt.text
emit spve.text
emit vkl.text
emit icmd.text
emit igfx.text

// Mock Vulkan Linux WSI callbacks (portable do ... end)
mock_create_wl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		t0 = mem32[a1 + vkl.VkWaylandSurfaceCreateInfoKHR.s_type]
		movi @res, vkl.VK_STYPE_WAYLAND_SURFACE_CREATE_INFO_KHR
		if t0 ~= res then
			res = -1
			ret
		end
		movi @t0, 0x11223344
		mem64[a3] = t0
		res = 0
		ret
	end

mock_create_xlib:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		t0 = mem32[a1 + vkl.VkXlibSurfaceCreateInfoKHR.s_type]
		movi @res, vkl.VK_STYPE_XLIB_SURFACE_CREATE_INFO_KHR
		if t0 ~= res then
			res = -1
			ret
		end
		movi @t0, 0x55667788
		mem64[a3] = t0
		res = 0
		ret
	end

mock_create_sc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		t0 = mem32[a1 + vk.VkSwapchainCreateInfoKHR.extent_w]
		t0 = t0 << 16
		res = mem32[a1 + vk.VkSwapchainCreateInfoKHR.extent_h]
		t0 = t0 | res
		mem64[a3] = t0
		res = 0
		ret
	end

mock_get_imgs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		t0 = 2
		mem32[a2] = t0
		movi @t0, 0xa001
		mem64[a3 + 0] = t0
		movi @t0, 0xa002
		mem64[a3 + 8] = t0
		res = 0
		ret
	end

mock_create_view:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0 = mem64[a1 + vk.VkImageViewCreateInfo.image]
		movi @t1, 0x1000
		t0 = t0 + t1
		mem64[a3] = t0
		res = 0
		ret
	end

mock_noop:
	do
		let res @ abi.ret0
		res = 0
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let p0 @ abi.s0, p1 @ abi.s1
		frame save abi.s0, abi.s1, abi.lr, locals(spv_buf: u32[512], w: spve.SpvWriter, args: u32[4], mprops: u32[16], bdesc: vkrt.VkImageBarrierDesc, barr: vk.VkImageMemoryBarrier, procs: vkl.VkLinuxProcs, sc: vkl.VkLinuxSwapchain, st: icmd.BatchStream, batch: u32[128], pass: gt.GpuRenderPass, surf: mi.RenderSurfaceState), align 16
			// ---- 1. spirv_emit VS & FS verification ----
			addr_stack @a0, frame.spv_buf
			invoke spve.emit_lit_mesh_vs
			if res <u 20 then
				a0 = 10
				goto .fail
			end
			addr_stack @p0, frame.spv_buf
			t0 = mem32[p0 + 0]
			movi @t1, spv.SPV_MAGIC
			if t0 ~= t1 then
				a0 = 11
				goto .fail
			end
			t0 = mem32[p0 + 12]
			if t0 ~= 48 then
				a0 = 12
				goto .fail
			end

			addr_stack @a0, frame.spv_buf
			invoke spve.emit_lit_mesh_fs
			if res <u 20 then
				a0 = 13
				goto .fail
			end
			t0 = mem32[p0 + 0]
			movi @t1, spv.SPV_MAGIC
			if t0 ~= t1 then
				a0 = 14
				goto .fail
			end
			t0 = mem32[p0 + 12]
			if t0 ~= 98 then
				a0 = 15
				goto .fail
			end

			// Low-level SpvWriter + op_words
			addr_stack @a0, frame.w
			addr_stack @a1, frame.spv_buf
			invoke spve.init
			t0 = 11
			mem32[stack + frame.args + 0] = t0
			t0 = 22
			mem32[stack + frame.args + 4] = t0
			t0 = 33
			mem32[stack + frame.args + 8] = t0
			addr_stack @a0, frame.w
			a1 = spv.OP_CONSTANT
			addr_stack @a2, frame.args
			a3 = 3
			invoke spve.op_words
			addr_stack @a0, frame.w
			a1 = 42
			invoke spve.finish
			if res ~= 36 then
				a0 = 16
				goto .fail
			end
			t0 = mem32[p0 + 20]
			movi @t1, (4 << 16) | spv.OP_CONSTANT
			if t0 ~= t1 then
				a0 = 17
				goto .fail
			end

			// ---- 2. vk_rt find_memory_type & fill_image_barrier ----
			t0 = 3
			mem32[stack + frame.mprops + 0] = t0
			t0 = 1
			mem32[stack + frame.mprops + 4] = t0
			t0 = 6
			mem32[stack + frame.mprops + 12] = t0
			t0 = 14
			mem32[stack + frame.mprops + 20] = t0
			addr_stack @a0, frame.mprops
			a1 = 0x6
			a2 = 6
			invoke vkrt.find_memory_type
			if res ~= 1 then
				a0 = 20
				goto .fail
			end
			addr_stack @a0, frame.mprops
			a1 = 0x1
			a2 = 6
			invoke vkrt.find_memory_type
			t1 = -1
			if res ~= t1 then
				a0 = 21
				goto .fail
			end

			movi @t0, 0xdeadbeef
			mem64[stack + frame.bdesc + vkrt.VkImageBarrierDesc.image] = t0
			t0 = vk.VK_IMAGE_ASPECT_COLOR_BIT
			mem32[stack + frame.bdesc + vkrt.VkImageBarrierDesc.aspect_mask] = t0
			t0 = vk.VK_IMAGE_LAYOUT_UNDEFINED
			mem32[stack + frame.bdesc + vkrt.VkImageBarrierDesc.old_layout] = t0
			t0 = vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
			mem32[stack + frame.bdesc + vkrt.VkImageBarrierDesc.new_layout] = t0
			t0 = 0
			mem32[stack + frame.bdesc + vkrt.VkImageBarrierDesc.src_access] = t0
			t0 = vk.VK_ACCESS_TRANSFER_READ_BIT
			mem32[stack + frame.bdesc + vkrt.VkImageBarrierDesc.dst_access] = t0
			addr_stack @a0, frame.barr
			addr_stack @a1, frame.bdesc
			invoke vkrt.fill_image_barrier
			t0 = mem32[stack + frame.barr + vk.VkImageMemoryBarrier.s_type]
			if t0 ~= vk.VK_STYPE_IMAGE_MEMORY_BARRIER then
				a0 = 22
				goto .fail
			end

			// ---- 3. vk_linux Wayland + Xlib surface + swapchain resize ----
			addr_stack @p0, frame.procs
			addr.near @t0, mock_create_wl
			mem64[p0 + vkl.VkLinuxProcs.create_wayland_surface] = t0
			addr.near @t0, mock_create_xlib
			mem64[p0 + vkl.VkLinuxProcs.create_xlib_surface] = t0
			addr.near @t0, mock_noop
			mem64[p0 + vkl.VkLinuxProcs.destroy_surface] = t0
			mem64[p0 + vkl.VkLinuxProcs.get_surface_caps] = t0
			mem64[p0 + vkl.VkLinuxProcs.destroy_swapchain] = t0
			mem64[p0 + vkl.VkLinuxProcs.device_wait_idle] = t0
			mem64[p0 + vkl.VkLinuxProcs.destroy_image_view] = t0
			addr.near @t0, mock_create_sc
			mem64[p0 + vkl.VkLinuxProcs.create_swapchain] = t0
			addr.near @t0, mock_get_imgs
			mem64[p0 + vkl.VkLinuxProcs.get_swapchain_images] = t0
			addr.near @t0, mock_create_view
			mem64[p0 + vkl.VkLinuxProcs.create_image_view] = t0

			addr_stack @p1, frame.sc
			t0 = 0
			a0 = 0
			while a0 <u 26 do
				mem64[p1 + a0 * 8] = t0
				a0 = a0 + 1
			end
			t0 = 0x100
			mem64[p1 + vkl.VkLinuxSwapchain.instance] = t0
			t0 = 0x200
			mem64[p1 + vkl.VkLinuxSwapchain.phys_dev] = t0
			t0 = 0x300
			mem64[p1 + vkl.VkLinuxSwapchain.device] = t0

			a0 := p0
			a1 := p1
			movi @a2, 0x1111
			movi @a3, 0x2222
			invoke vkl.create_wayland_surface
			if res ~= 0 then
				a0 = 30
				goto .fail
			end
			t0 = mem32[p1 + vkl.VkLinuxSwapchain.wsi_kind]
			if t0 ~= vkl.VK_WSI_WAYLAND then
				a0 = 31
				goto .fail
			end

			a0 := p0
			a1 := p1
			movi @a2, 0x3333
			movi @a3, 0x4444
			invoke vkl.create_xlib_surface
			if res ~= 0 then
				a0 = 32
				goto .fail
			end
			t0 = mem32[p1 + vkl.VkLinuxSwapchain.wsi_kind]
			if t0 ~= vkl.VK_WSI_XLIB then
				a0 = 33
				goto .fail
			end

			a0 := p0
			a1 := p1
			a2 = 1280
			a3 = 720
			invoke vkl.resize
			if res ~= 0 then
				a0 = 34
				goto .fail
			end
			t0 = mem32[p1 + vkl.VkLinuxSwapchain.width]
			if t0 ~= 1280 then
				a0 = 35
				goto .fail
			end
			t0 = mem32[p1 + vkl.VkLinuxSwapchain.image_count]
			if t0 ~= 2 then
				a0 = 36
				goto .fail
			end
			t0 = mem64[p1 + vkl.VkLinuxSwapchain.views + 0]
			movi @t1, 0xb001
			if t0 ~= t1 then
				a0 = 37
				goto .fail
			end
			a0 := p0
			a1 := p1
			invoke vkl.destroy
			if res ~= 0 then
				a0 = 38
				goto .fail
			end

			// ---- 4. Intel Gen12/Xe R32_UINT surface state & depth-only D32F pass ----
			addr_stack @p1, frame.pass
			t0 = 0
			a0 = 0
			while a0 <u 16 do
				mem64[p1 + a0 * 8] = t0
				a0 = a0 + 1
			end
			movi @t0, 0x100000
			mem64[p1 + gt.GpuRenderPass.color_gpu_va] = t0
			t0 = 256
			mem32[p1 + gt.GpuRenderPass.width] = t0
			t0 = 256
			mem32[p1 + gt.GpuRenderPass.height] = t0
			t0 = gt.GPU_COLOR_R32_UINT
			mem32[p1 + gt.GpuRenderPass.color_swap] = t0
			addr_stack @a0, frame.surf
			a1 := p1
			invoke igfx.write_rt_surface_state
			if res ~= gt.GPU_OK then
				a0 = 40
				goto .fail
			end
			t0 = mem32[stack + frame.surf + mi.RenderSurfaceState.dw0]
			movi @t1, mi.SURF_TYPE_2D | (0x0d7 << 18) | mi.SURF_VALIGN_4 | mi.SURF_HALIGN_4
			if t0 ~= t1 then
				a0 = 41
				goto .fail
			end

			// Depth-only D32F pass (GPU_COLOR_NONE + depth_gpu_va != 0)
			t0 = 0
			mem64[p1 + gt.GpuRenderPass.color_gpu_va] = t0
			movi @t0, gt.GPU_COLOR_NONE
			mem32[p1 + gt.GpuRenderPass.color_swap] = t0
			// First verify rejection when depth_gpu_va == 0
			addr_stack @a0, frame.st
			addr_stack @a1, frame.batch
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			a1 := p1
			invoke igfx.emit_render_pass
			movi @t1, gt.GPU_ERR_INVALID
			if res ~= t1 then
				a0 = 42
				goto .fail
			end
			// Now set depth_gpu_va != 0 and verify 3DSTATE_DEPTH_BUFFER is emitted
			movi @t0, 0x200000
			mem64[p1 + gt.GpuRenderPass.depth_gpu_va] = t0
			t0 = 3
			mem32[p1 + gt.GpuRenderPass.vertex_count] = t0
			addr_stack @a0, frame.st
			a1 := p1
			invoke igfx.emit_render_pass
			if res ~= gt.GPU_OK then
				a0 = 43
				goto .fail
			end
			addr_stack @p0, frame.batch
			// DW0 = PIPELINE_SELECT_3D, DW1 = 3DSTATE_DEPTH_BUFFER
			t0 = mem32[p0 + 4]
			movi @t1, mi.CMD_3DSTATE_DEPTH_BUFFER
			if t0 ~= t1 then
				a0 = 44
				goto .fail
			end

			a0 = 0
			sys_trap sys.SYS_EXIT
			.fail:
			sys_trap sys.SYS_EXIT
		end
	end

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/rt_dual.asm" -o "$TMP/rt_dual_x64"
chmod +x "$TMP/rt_dual_x64"
run_x64 "$TMP/rt_dual_x64"
echo "PASS: rt_dual_x64 exited 0 (spirv_emit + vk_rt + vk_linux + intel/gfx R32_UINT/D32F)"

"$SAPPHIRE" build --target aapcs64 "$TMP/rt_dual.asm" -o "$TMP/rt_dual_a64"
chmod +x "$TMP/rt_dual_a64"
run_a64 "$TMP/rt_dual_a64"
echo "PASS: rt_dual_a64 exited 0 (spirv_emit + vk_rt + vk_linux + intel/gfx R32_UINT/D32F)"

echo "=== 5. x86_64 runtime test: AMD RDNA2/3 R32_UINT & depth-only D32F PM4 emission ==="
cat > "$TMP/rt_amd.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/gpu/types.asm" as gt
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

emit apm4.text
emit agfx.text

_start:
	sub rsp, 256
	// Setup AmdPm4Stream at [rsp+0], AmdGfxDrawDesc at [rsp+64]
	lea rdi, [rsp + 0]
	lea rsi, [rel pm4_buf]
	mov rdx, 1024
	call apm4.init

	// Zero AmdGfxDrawDesc (128B)
	lea rbx, [rsp + 64]
	xor eax, eax
	mov ecx, 16
.zlp:
	mov [rbx + rcx * 8 - 8], rax
	loop .zlp

	mov qword [rbx + agfx.AmdGfxDrawDesc.color_gpu_va], 0x100000
	mov dword [rbx + agfx.AmdGfxDrawDesc.width], 256
	mov dword [rbx + agfx.AmdGfxDrawDesc.height], 256
	mov qword [rbx + agfx.AmdGfxDrawDesc.vs_gpu_va], 0x200000
	mov dword [rbx + agfx.AmdGfxDrawDesc.vs_vgprs], 16
	mov dword [rbx + agfx.AmdGfxDrawDesc.vs_num_params], 1
	mov qword [rbx + agfx.AmdGfxDrawDesc.fs_gpu_va], 0x300000
	mov dword [rbx + agfx.AmdGfxDrawDesc.fs_vgprs], 16
	mov qword [rbx + agfx.AmdGfxDrawDesc.vb_gpu_va], 0x400000
	mov dword [rbx + agfx.AmdGfxDrawDesc.vb_stride], 32
	mov dword [rbx + agfx.AmdGfxDrawDesc.vertex_count], 3

	// 1. GPU_COLOR_R32_UINT (3)
	mov dword [rbx + agfx.AmdGfxDrawDesc.color_swap], gt.GPU_COLOR_R32_UINT
	lea rdi, [rsp + 0]
	mov rsi, rbx
	call agfx.emit_draw
	cmp rax, 1
	jne .fail1

	// Scan PM4 stream for CB_COLOR0_INFO = COLOR_32 | NUMBER_UINT(4) | BLEND_BYPASS
	lea r8, [rel pm4_buf]
	mov r9, [rsp + apm4.AmdPm4Stream.dwords]
	xor ecx, ecx
	xor r10d, r10d
	mov r11d, (ag3d.COLOR_32 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (4 << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_BYPASS_MASK
.scan1:
	cmp rcx, r9
	jae .scan1_end
	cmp dword [r8 + rcx * 4], r11d
	jne .scan1_nx
	mov r10d, 1
.scan1_nx:
	inc rcx
	jmp .scan1
.scan1_end:
	test r10d, r10d
	jz .fail2

	// 2. Negative test: GPU_COLOR_NONE without depth_gpu_va must fail & rollback
	lea rdi, [rsp + 0]
	lea rsi, [rel pm4_buf]
	mov rdx, 1024
	call apm4.init
	mov qword [rbx + agfx.AmdGfxDrawDesc.color_gpu_va], 0
	mov qword [rbx + agfx.AmdGfxDrawDesc.depth_gpu_va], 0
	mov dword [rbx + agfx.AmdGfxDrawDesc.color_swap], gt.GPU_COLOR_NONE
	lea rdi, [rsp + 0]
	mov rsi, rbx
	call agfx.emit_draw
	test rax, rax
	jnz .fail3
	cmp qword [rsp + apm4.AmdPm4Stream.dwords], 0
	jne .fail4

	// 3. Depth-only D32F pass: GPU_COLOR_NONE with 64KiB-aligned depth_gpu_va != 0 must succeed
	mov qword [rbx + agfx.AmdGfxDrawDesc.depth_gpu_va], 0x500000
	lea rdi, [rsp + 0]
	mov rsi, rbx
	call agfx.emit_draw
	cmp rax, 1
	jne .fail5

	xor edi, edi
	mov eax, sys.SYS_EXIT
	syscall

.fail1: mov edi, 1
	jmp .die
.fail2: mov edi, 2
	jmp .die
.fail3: mov edi, 3
	jmp .die
.fail4: mov edi, 4
	jmp .die
.fail5: mov edi, 5
.die:
	mov eax, sys.SYS_EXIT
	syscall

_text_end:
align 4096
region bss, nobits
pm4_buf: reserve u32[1024]
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/rt_amd.asm" -o "$TMP/rt_amd_x64"
chmod +x "$TMP/rt_amd_x64"
run_x64 "$TMP/rt_amd_x64"
echo "PASS: rt_amd_x64 exited 0 (AMD RDNA2/3 R32_UINT & depth-only D32F PM4 verified)"

echo "=== 6. AArch64 runtime test: Adreno A7xx R32_UINT & depth-only D32F PM4 emission ==="
cat > "$TMP/rt_adreno.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/gpu/types.asm" as gt
import "std/gpu/adreno/a7xx_3d_regs.asm" as r3d
import "std/gpu/adreno/pm4.hydro" as pm4
import "std/gpu/adreno/gfx.hydro" as gfx

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

emit pm4.text
emit gfx.text

_start:
	sub sp, sp, 320
	// Pm4Stream at [sp+0], GfxDrawDesc at [sp+48], GfxDrawExt at [sp+176], GfxDrawState at [sp+224]
	add x0, sp, 0
	addr x1, pm4_buf
	mov x2, 1024
	bl pm4.init

	// Zero GfxDrawDesc (128B) + GfxDrawExt (40B) + padding + GfxDrawState (64B)
	add x19, sp, 48
	mov x9, 0
.zlp:
	str xzr, [x19, x9]
	add x9, x9, 8
	cmp x9, 240
	b.lo .zlp

	movi x9, 0x100000
	str x9, [x19, gfx.GfxDrawDesc.color_gpu_va]
	mov w9, 256 * 4
	str w9, [x19, gfx.GfxDrawDesc.color_pitch]
	mov w9, 256
	str w9, [x19, gfx.GfxDrawDesc.width]
	str w9, [x19, gfx.GfxDrawDesc.height]
	movi x9, 0x200000
	str x9, [x19, gfx.GfxDrawDesc.vs_gpu_va]
	mov w9, 1
	str w9, [x19, gfx.GfxDrawDesc.vs_instrlen]
	mov w9, 8
	str w9, [x19, gfx.GfxDrawDesc.vs_full_regs]
	movi x9, 0x300000
	str x9, [x19, gfx.GfxDrawDesc.fs_gpu_va]
	mov w9, 1
	str w9, [x19, gfx.GfxDrawDesc.fs_instrlen]
	mov w9, 8
	str w9, [x19, gfx.GfxDrawDesc.fs_full_regs]
	movi x9, 0x400000
	str x9, [x19, gfx.GfxDrawDesc.vb_gpu_va]
	mov w9, 96
	str w9, [x19, gfx.GfxDrawDesc.vb_size]
	mov w9, 32
	str w9, [x19, gfx.GfxDrawDesc.vb_stride]
	mov w9, 3
	str w9, [x19, gfx.GfxDrawDesc.vertex_count]

	// 1. GPU_COLOR_R32_UINT (3): verify FMT6_32_UINT (0x4b), SP_FS_MRT_0 (0x24b), RB/SP_BLEND_CNTL (1<<8)
	add x20, sp, 176
	mov w9, gt.GPU_COLOR_R32_UINT
	str w9, [x20, gfx.GfxDrawExt.color_swap]
	add x0, sp, 0
	mov x1, x19
	mov x2, x20
	bl gfx.emit_draw_ex
	cmp x0, 1
	b.ne .fail1

	// RB_MRT_BUF_INFO_0 == FMT6_32_UINT (0x4b)
	movi w0, r3d.RB_MRT_BUF_INFO_0
	mov w1, 0x4b
	ldr x2, [sp, pm4.Pm4Stream.dwords]
	bl find_pkt4_pair
	cbz w0, .fail2

	// SP_FS_MRT_0 == FMT6_32_UINT | SP_FS_MRT_COLOR_UINT (0x24b)
	movi w0, r3d.SP_FS_MRT_0
	mov w1, 0x24b
	ldr x2, [sp, pm4.Pm4Stream.dwords]
	bl find_pkt4_pair
	cbz w0, .fail6

	// RB_BLEND_CNTL sets INDEPENDENT_BLEND (1 << 8)
	movi w0, r3d.RB_BLEND_CNTL_OFFSET
	movi w1, (0xffff << 16) | (1 << 8)
	ldr x2, [sp, pm4.Pm4Stream.dwords]
	bl find_pkt4_pair
	cbz w0, .fail7

	// SP_BLEND_CNTL sets UNK8 (1 << 8)
	movi w0, r3d.SP_BLEND_CNTL_OFFSET
	mov w1, 1 << 8
	ldr x2, [sp, pm4.Pm4Stream.dwords]
	bl find_pkt4_pair
	cbz w0, .fail8

	// 2. Negative test: GPU_COLOR_NONE without depth_gpu_va must fail & rollback
	add x0, sp, 0
	addr x1, pm4_buf
	mov x2, 1024
	bl pm4.init
	str xzr, [x19, gfx.GfxDrawDesc.color_gpu_va]
	str wzr, [x19, gfx.GfxDrawDesc.color_pitch]
	str xzr, [x19, gfx.GfxDrawDesc.depth_gpu_va]
	mov w9, -1
	str w9, [x20, gfx.GfxDrawExt.color_swap]
	add x0, sp, 0
	mov x1, x19
	mov x2, x20
	bl gfx.emit_draw_ex
	cbnz x0, .fail3
	ldr x10, [sp, pm4.Pm4Stream.dwords]
	cbnz x10, .fail4

	// 3. Depth-only D32F pass: GPU_COLOR_NONE with 4096B-aligned depth_gpu_va != 0 must succeed
	movi x9, 0x500000
	str x9, [x19, gfx.GfxDrawDesc.depth_gpu_va]
	mov w9, 256 * 4
	str w9, [x19, gfx.GfxDrawDesc.depth_pitch]
	add x0, sp, 0
	mov x1, x19
	mov x2, x20
	bl gfx.emit_draw_ex
	cmp x0, 1
	b.ne .fail5

	// 4. 2-MRT (BGRA8 + R32U): verify SP_FS_MRT_1 == 0x24b, RB_MRT_BUF_INFO_1 == 0x4b, RB_BLEND_CNTL INDEPENDENT_BLEND
	add x0, sp, 0
	addr x1, pm4_buf
	mov x2, 1024
	bl pm4.init
	movi x9, 0x100000
	str x9, [x19, gfx.GfxDrawDesc.color_gpu_va]
	mov w9, 256 * 4
	str w9, [x19, gfx.GfxDrawDesc.color_pitch]
	mov w9, 1
	str w9, [x20, gfx.GfxDrawExt.color_swap]
	add x21, sp, 224
	mov w9, 5
	str w9, [x21, gfx.GfxDrawState.mrt1_fmt]
	movi x9, 0x600000
	str x9, [x21, gfx.GfxDrawState.mrt1_gpu_va]
	mov w9, 256 * 4
	str w9, [x21, gfx.GfxDrawState.mrt1_pitch]
	add x0, sp, 0
	mov x1, x19
	mov x2, x20
	mov x3, x21
	bl gfx.emit_draw_ex2
	cmp x0, 1
	b.ne .fail9

	movi w0, gfx.SP_FS_MRT_1
	mov w1, 0x24b
	ldr x2, [sp, pm4.Pm4Stream.dwords]
	bl find_pkt4_pair
	cbz w0, .fail10

	movi w0, gfx.RB_MRT_BUF_INFO_1
	mov w1, 0x4b
	ldr x2, [sp, pm4.Pm4Stream.dwords]
	bl find_pkt4_pair
	cbz w0, .fail11

	movi w0, r3d.RB_BLEND_CNTL_OFFSET
	movi w1, (0xffff << 16) | (1 << 8)
	ldr x2, [sp, pm4.Pm4Stream.dwords]
	bl find_pkt4_pair
	cbz w0, .fail12

	mov x0, 0
	mov x8, sys.SYS_EXIT
	svc 0

.fail1: mov x0, 1
	b .die
.fail2: mov x0, 2
	b .die
.fail3: mov x0, 3
	b .die
.fail4: mov x0, 4
	b .die
.fail5: mov x0, 5
	b .die
.fail6: mov x0, 6
	b .die
.fail7: mov x0, 7
	b .die
.fail8: mov x0, 8
	b .die
.fail9: mov x0, 9
	b .die
.fail10: mov x0, 10
	b .die
.fail11: mov x0, 11
	b .die
.fail12: mov x0, 12
.die:
	mov x8, sys.SYS_EXIT
	svc 0

find_pkt4_pair:
	// (w0=target_reg, w1=expected_val, x2=total_dwords) -> w0=1 if found, 0 otherwise
	// Walks PM4 Type-4 (cnt = hdr & 0x7f, base = (hdr >> 8) & 0x7ffff) and Type-7 (cnt = hdr & 0x7fff) packets.
	cbz x2, .fp_no
	addr x9, pm4_buf
	mov x11, 0
.fp_lp:
	cmp x11, x2
	b.hs .fp_no
	ldr w12, [x9, x11, lsl 2]
	lsr w13, w12, 28
	cmp w13, 4
	b.ne .fp_not4
	and w14, w12, 0x7f
	lsr w15, w12, 8
	movi w16, 0x7ffff
	and w15, w15, w16
	cmp w0, w15
	b.lo .fp_skip4
	sub w16, w0, w15
	cmp w16, w14
	b.hs .fp_skip4
	add x17, x11, 1
	add x17, x17, x16
	cmp x17, x2
	b.hs .fp_no
	ldr w13, [x9, x17, lsl 2]
	cmp w13, w1
	b.eq .fp_yes
.fp_skip4:
	add x11, x11, 1
	add x11, x11, x14
	b .fp_lp
.fp_not4:
	cmp w13, 7
	b.ne .fp_step1
	and w14, w12, 0x7fff
	add x11, x11, 1
	add x11, x11, x14
	b .fp_lp
.fp_step1:
	add x11, x11, 1
	b .fp_lp
.fp_yes:
	mov w0, 1
	ret
.fp_no:
	mov w0, 0
	ret

_text_end:
align 4096
region bss, nobits
pm4_buf: reserve u32[1024]
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/rt_adreno.asm" -o "$TMP/rt_adreno_a64"
chmod +x "$TMP/rt_adreno_a64"
run_a64 "$TMP/rt_adreno_a64"
echo "PASS: rt_adreno_a64 exited 0 (Adreno A7xx R32_UINT & depth-only D32F PM4 verified)"

echo "=== 7. AArch64 runtime test: Adreno A7xx COPY_FILL_U32 O(log N) CP_MEMCPY doubling PM4 oracle (#249) ==="
cat > "$TMP/rt_adreno_fill.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/elf64_exe.asm" as elf_exe
import "std/mem.hydro" as smem
import "std/gpu/mem.hydro" as gmem
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/pm4.hydro" as pm4
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/drivers/gpu_ops.asm" as br
import "std/bifrost/drivers/adreno.asm" as adrv

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

emit linux.text
emit smem.text
emit bcore.text
emit gmem.text
emit br.text
emit adrv.core

// verify_fill_pm4(ib_buf, start_dw, end_dw, dst_va, fill_val, total_dw) -> 1 ok / 0 fail
// Args passed in struct VerifyArgs at a0:
//   +0  ib_buf:   u64
//   +8  start_dw: u64
//   +16 end_dw:   u64
//   +24 dst_va:   u64
//   +32 total_dw: u64
//   +40 fill_val: u32
verify_fill_pm4:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let argp @ abi.s0, pos @ abi.s1, end_dw @ abi.s2, covered @ abi.s3, dst_va @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr_mw: u32, hdr_wmw: u32, hdr_wfm: u32, hdr_mc: u32), align 16
			argp := a0
			pos = mem64[argp + 8]
			end_dw = mem64[argp + 16]
			dst_va = mem64[argp + 24]

			// Must emit < 2 KiB (< 512 dwords) and at least 6 dwords (seed + WMW + WFM)
			t0 := end_dw
			t0 -= pos
			if t0 <u 6 then
				r0 = 0
				goto .done
			end
			if t0 >=u 512 then
				r0 = 0
				goto .done
			end

			// Compute expected PM4 Type-7 headers
			a0 = pm4r.CP_MEM_WRITE
			a1 = 3
			invoke pm4.pkt7_hdr
			mem32[stack + frame.hdr_mw] = r0:32
			a0 = pm4r.CP_WAIT_MEM_WRITES
			a1 = 0
			invoke pm4.pkt7_hdr
			mem32[stack + frame.hdr_wmw] = r0:32
			a0 = pm4r.CP_WAIT_FOR_ME
			a1 = 0
			invoke pm4.pkt7_hdr
			mem32[stack + frame.hdr_wfm] = r0:32
			a0 = pm4r.CP_MEMCPY
			a1 = 5
			invoke pm4.pkt7_hdr
			mem32[stack + frame.hdr_mc] = r0:32

			// 1. Verify seed CP_MEM_WRITE(dst_va, fill_val) + CP_WAIT_MEM_WRITES + CP_WAIT_FOR_ME
			a0 = mem64[argp + 0]
			t0 := pos
			t0 <<= 2
			a0 += t0
			t0:32 = mem32[a0 + 0]
			t1:32 = mem32[stack + frame.hdr_mw]
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .done
			end
			t0:32 = mem32[a0 + 4]
			t1 := dst_va
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .done
			end
			t0:32 = mem32[a0 + 8]
			t1 := dst_va
			t1 >>= 32
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .done
			end
			t0:32 = mem32[a0 + 12]
			t1:32 = mem32[argp + 40]
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .done
			end
			t0:32 = mem32[a0 + 16]
			t1:32 = mem32[stack + frame.hdr_wmw]
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .done
			end
			t0:32 = mem32[a0 + 20]
			t1:32 = mem32[stack + frame.hdr_wfm]
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .done
			end

			pos += 6
			covered = 1

			// 2. Verify each doubling CP_MEMCPY + CP_WAIT_MEM_WRITES + CP_WAIT_FOR_ME step (#269)
			while pos <u end_dw do
				t0 := end_dw
				t0 -= pos
				if t0 <u 8 then
					r0 = 0
					goto .done
				end
				a0 = mem64[argp + 0]
				t0 := pos
				t0 <<= 2
				a0 += t0

				// Header == CP_MEMCPY(cnt=5)
				t0:32 = mem32[a0 + 0]
				t1:32 = mem32[stack + frame.hdr_mc]
				if t0:32 ~= t1:32 then
					r0 = 0
					goto .done
				end

				// Expected chunk = min(covered, total_dw - covered, 0x40000)
				a1 = mem64[argp + 32]
				a1 -= covered
				if a1 >u covered then
					a1 := covered
				end
				movi @t0, 0x40000
				if a1 >u t0 then
					a1 := t0
				end
				t0:32 = mem32[a0 + 4]
				if t0:32 ~= a1:32 then
					r0 = 0
					goto .done
				end

				// src_va == dst_va
				t0:32 = mem32[a0 + 8]
				t1 := dst_va
				if t0:32 ~= t1:32 then
					r0 = 0
					goto .done
				end
				t0:32 = mem32[a0 + 12]
				t1 := dst_va
				t1 >>= 32
				if t0:32 ~= t1:32 then
					r0 = 0
					goto .done
				end

				// copy_dst_va == dst_va + (covered << 2)
				t1 := covered
				t1 <<= 2
				t1 += dst_va
				t0:32 = mem32[a0 + 16]
				if t0:32 ~= t1:32 then
					r0 = 0
					goto .done
				end
				t0:32 = mem32[a0 + 20]
				t1 >>= 32
				if t0:32 ~= t1:32 then
					r0 = 0
					goto .done
				end

				// Barriers == CP_WAIT_MEM_WRITES + CP_WAIT_FOR_ME (#269)
				t0:32 = mem32[a0 + 24]
				t1:32 = mem32[stack + frame.hdr_wmw]
				if t0:32 ~= t1:32 then
					r0 = 0
					goto .done
				end
				t0:32 = mem32[a0 + 28]
				t1:32 = mem32[stack + frame.hdr_wfm]
				if t0:32 ~= t1:32 then
					r0 = 0
					goto .done
				end

				covered += a1
				pos += 8
			end

			// 3. Exact final coverage == total_dw
			t0 = mem64[argp + 32]
			if covered ~= t0 then
				r0 = 0
				goto .done
			end
			r0 = 1
			.done:
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, locals(dev: bt.Device, cmd: bt.Cmd, cp: bt.Copy, va: u64[6]), align 16
			// Zero dev, cmd, ops_buf
			addr_stack @a0, frame.dev
			a1 = bt.Device.SIZE
			invoke smem.zero
			addr_stack @a0, frame.cmd
			a1 = bt.Cmd.SIZE
			invoke smem.zero
			addr.near @a0, ops_buf
			movi @a1, adrv.HDR_BYTES
			invoke smem.zero

			addr_stack @t0, frame.dev
			mem64[stack + frame.cmd + bt.Cmd.dev] = t0
			addr.near @t0, ops_buf
			mem64[stack + frame.cmd + bt.Cmd.ops] = t0
			addr.near @t0, ib_buf
			mem64[stack + frame.cmd + bt.Cmd.ib_cpu_va] = t0
			movi @t0, 4096
			mem64[stack + frame.cmd + bt.Cmd.ib_cap] = t0

			// Case 1: bytes == 0 -> OK, cursor unchanged
			t0 = 16
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			addr_stack @a0, frame.cp
			a1 = bt.Copy.SIZE
			invoke smem.zero
			t0 = bt.CopyKind.FILL_U32
			mem32[stack + frame.cp + bt.Copy.kind] = t0:32
			movi @t0, 0x100000
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			if r0 ~= bt.Status.OK then
				a0 = 1
				goto .fail
			end
			t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
			if t0 ~= 16 then
				a0 = 2
				goto .fail
			end

			// Case 2: misaligned bytes (5) -> INVALID, cursor unchanged
			t0 = 5
			mem64[stack + frame.cp + bt.Copy.bytes] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 3
				goto .fail
			end
			t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
			if t0 ~= 16 then
				a0 = 4
				goto .fail
			end

			// Case 3: misaligned dst_va -> INVALID, cursor unchanged
			movi @t0, 0x100002
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			t0 = 16
			mem64[stack + frame.cp + bt.Copy.bytes] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 5
				goto .fail
			end
			t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
			if t0 ~= 16 then
				a0 = 6
				goto .fail
			end

			// Case 4: dst_va == 0 -> INVALID, cursor unchanged
			t0 = 0
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 7
				goto .fail
			end

			// Case 5: 1 dword (4 B) with cursor != 0 -> exact 24 B (seed + WMW + WFM, 0 memcpy)
			t0 = 16
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			movi @t0, 0x100000000
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			movi @t0:32, 0x12345678
			mem32[stack + frame.cp + bt.Copy.src_va] = t0:32
			t0 = 4
			mem64[stack + frame.cp + bt.Copy.bytes] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			if r0 ~= bt.Status.OK then
				a0 = 8
				goto .fail
			end
			t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
			if t0 ~= 40 then
				a0 = 9
				goto .fail
			end
			addr.near @t1, ib_buf
			mem64[stack + frame.va + 0] = t1
			t1 = 4
			mem64[stack + frame.va + 8] = t1
			t0 >>= 2
			mem64[stack + frame.va + 16] = t0
			movi @t1, 0x100000000
			mem64[stack + frame.va + 24] = t1
			t1 = 1
			mem64[stack + frame.va + 32] = t1
			movi @t1:32, 0x12345678
			mem32[stack + frame.va + 40] = t1:32
			addr_stack @a0, frame.va
			invoke verify_fill_pm4
			if r0 ~= 1 then
				a0 = 10
				goto .fail
			end

			// Case 6: 320x240 R32U (307,200 B = 76,800 dw) with cursor=16 -> 568 B PM4 (< 2 KiB!)
			t0 = 16
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			movi @t0, 0x123400000
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			movi @t0:32, 0xdeadbeef
			mem32[stack + frame.cp + bt.Copy.src_va] = t0:32
			movi @t0, 307200
			mem64[stack + frame.cp + bt.Copy.bytes] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			if r0 ~= bt.Status.OK then
				a0 = 11
				goto .fail
			end
			t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
			if t0 ~= 584 then
				a0 = 12
				goto .fail
			end
			addr.near @t1, ib_buf
			mem64[stack + frame.va + 0] = t1
			t1 = 4
			mem64[stack + frame.va + 8] = t1
			t0 >>= 2
			mem64[stack + frame.va + 16] = t0
			movi @t1, 0x123400000
			mem64[stack + frame.va + 24] = t1
			movi @t1, 76800
			mem64[stack + frame.va + 32] = t1
			movi @t1:32, 0xdeadbeef
			mem32[stack + frame.va + 40] = t1:32
			addr_stack @a0, frame.va
			invoke verify_fill_pm4
			if r0 ~= 1 then
				a0 = 13
				goto .fail
			end

			// Case 7: 3440x1440 R32U (19,814,400 B = 4,953,600 dw) with cursor=16 -> 1176 B PM4 (1 MiB-capped chunks, < 2 KiB!)
			t0 = 16
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			movi @t0, 0x280000000
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			movi @t0:32, 0xcafebabe
			mem32[stack + frame.cp + bt.Copy.src_va] = t0:32
			movi @t0, 19814400
			mem64[stack + frame.cp + bt.Copy.bytes] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			if r0 ~= bt.Status.OK then
				a0 = 14
				goto .fail
			end
			t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
			if t0 ~= 1192 then
				a0 = 15
				goto .fail
			end
			addr.near @t1, ib_buf
			mem64[stack + frame.va + 0] = t1
			t1 = 4
			mem64[stack + frame.va + 8] = t1
			t0 >>= 2
			mem64[stack + frame.va + 16] = t0
			movi @t1, 0x280000000
			mem64[stack + frame.va + 24] = t1
			movi @t1, 4953600
			mem64[stack + frame.va + 32] = t1
			movi @t1:32, 0xcafebabe
			mem32[stack + frame.va + 40] = t1:32
			addr_stack @a0, frame.va
			invoke verify_fill_pm4
			if r0 ~= 1 then
				a0 = 16
				goto .fail
			end

			// Case 8: IB overflow returns OVERFLOW without advancing cmd.cursor
			t0 = 16
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			t0 = 64
			mem64[stack + frame.cmd + bt.Cmd.ib_cap] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.cp
			invoke adrv.copy
			movi @t1, bt.Status.OVERFLOW
			if r0 ~= t1 then
				a0 = 17
				goto .fail
			end
			t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
			if t0 ~= 16 then
				a0 = 18
				goto .fail
			end

			a0 = 0
			sys_trap sys.SYS_EXIT
			.fail:
			sys_trap sys.SYS_EXIT
		end
	end

_text_end:
align 4096
region bss, nobits
ops_buf: reserve u8[2112]
align 16
ib_buf: reserve u32[1024]
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/rt_adreno_fill.asm" -o "$TMP/rt_adreno_fill_a64"
chmod +x "$TMP/rt_adreno_fill_a64"
run_a64 "$TMP/rt_adreno_fill_a64"
echo "PASS: rt_adreno_fill_a64 exited 0 (320x240=568B & 3440x1440=1176B PM4 doubling + CP_WAIT_FOR_ME oracle verified)"

echo "=== 8. AArch64 runtime test: Adreno A7xx #273 (.BRANCHSTACK mask, independent VS/FS constants, Stage.VS_BUF) & #269 (LOAD_CLEAR CCU invalidate) ==="
cat > "$TMP/rt_adreno_i2a.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/elf64_exe.asm" as elf_exe
import "std/mem.hydro" as smem
import "std/gpu/mem.hydro" as gmem
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/a7xx_3d_regs.asm" as r3d
import "std/gpu/adreno/pm4.hydro" as pm4
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/drivers/gpu_ops.asm" as br
import "std/bifrost/drivers/adreno.asm" as adrv

// 1. MRT fragment shader with control flow -> .BRANCHSTACK MUST be masked & 0x7f (<= 64, no MRT flag leak!)
shader fragment sh_mrt_fs
	uniform pick_id @ 0
	mrt 0, rgba
	mrt 1, r32u
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	v5 = 1
	v6 = 1
	if u32 v5 == v6 then
		v4 = pick_id
	end
	end_shader
end

// 2. Compute shader with shared memory -> .BRANCHSTACK MUST preserve shared_kib in bits [15:8]!
shader compute sh_cs_lm, local=(16, 1, 1), shared=1024
	buffer out_buf @ 0
	v0 = local_id.x
	v1 = v0 << 2
	store_shared32 [v1], v0
	barrier
	v2 = load_shared32 [v1]
	store32 out_buf[v1], v2
	end_shader
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

emit linux.text
emit smem.text
emit bcore.text
emit gmem.text
emit br.text
emit adrv.core

align 128
sh_mrt_bin: emit sh_mrt_fs as adreno_a7xx
align 128
sh_cs_bin: emit sh_cs_lm as adreno_a7xx

// Compile-time #273 assertions:
assert sh_mrt_bin.BRANCHSTACK >= 2
assert sh_mrt_bin.BRANCHSTACK <= 64
assert (sh_cs_bin.BRANCHSTACK >> 8) == 1

// Helper: find_u32(buf, start_dw, end_dw, needle) -> index or -1
find_u32:
	do
		let buf @ abi.arg0, pos @ abi.arg1, end_dw @ abi.arg2, needle @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		while pos <u end_dw do
			t0 := pos
			t0 <<= 2
			t1:32 = mem32[buf + t0]
			if t1:32 == needle:32 then
				r0 := pos
				ret
			end
			pos += 1
		end
		r0 = -1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let h_col @ abi.s0, h_dep @ abi.s1, h_pipe @ abi.s2, end_dw @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dev: bt.Device, cmd: bt.Cmd, pass: bt.Pass, dr: bt.Draw, pipe: adrv.AdrenoGfxPipe, h_tmp: u64, hdr_wfi: u32, hdr_ccu_c: u32, hdr_ccu_d: u32, hdr_ls_vs: u32, hdr_ls_fs: u32, _p0: u32), align 16
			// Zero structures & initialize ResTable
			addr_stack @a0, frame.dev
			a1 = bt.Device.SIZE
			invoke smem.zero
			addr_stack @a0, frame.cmd
			a1 = bt.Cmd.SIZE
			invoke smem.zero
			addr.near @a0, ops_buf
			movi @a1, adrv.HDR_BYTES
			invoke smem.zero
			addr.near @a0, res_tbl
			a1 = bt.ResTable.SIZE
			invoke smem.zero
			addr.near @a0, res_slots
			movi @a1, bt.ResSlot.SIZE * 8
			invoke smem.zero

			addr.near @a0, res_tbl
			addr.near @a1, res_slots
			a2 = 8
			invoke bcore.table_init

			addr.near @t0, res_tbl
			mem64[stack + frame.dev + bt.Device.state] = t0
			addr_stack @t0, frame.dev
			mem64[stack + frame.cmd + bt.Cmd.dev] = t0
			addr.near @t0, ops_buf
			mem64[stack + frame.cmd + bt.Cmd.ops] = t0
			addr.near @t0, ib_buf
			mem64[stack + frame.cmd + bt.Cmd.ib_cpu_va] = t0
			movi @t0, 16384
			mem64[stack + frame.cmd + bt.Cmd.ib_cap] = t0

			// Register color texture (64x64 RGBA8, pitch=256, size=16384)
			addr.near @a0, res_tbl
			a1 = bt.ResKind.TEXTURE
			addr_stack @a2, frame.h_tmp
			invoke bcore.table_alloc
			h_col = mem64[stack + frame.h_tmp]
			addr.near @a0, res_tbl
			a1 := h_col
			a2 = bt.ResKind.TEXTURE
			invoke bcore.table_get
			movi @t0, 0x10000000
			mem64[r0 + bt.ResSlot.va] = t0
			movi @t0, 16384
			mem64[r0 + bt.ResSlot.size] = t0
			movi @t0, (256 << 32) | (64 << 16) | 64
			mem64[r0 + bt.ResSlot.aux0] = t0
			t0 = bt.Format.RGBA8
			mem64[r0 + bt.ResSlot.aux1] = t0

			// Register depth texture (64x64 D32F, pitch=256, size=16384)
			addr.near @a0, res_tbl
			a1 = bt.ResKind.TEXTURE
			addr_stack @a2, frame.h_tmp
			invoke bcore.table_alloc
			h_dep = mem64[stack + frame.h_tmp]
			addr.near @a0, res_tbl
			a1 := h_dep
			a2 = bt.ResKind.TEXTURE
			invoke bcore.table_get
			movi @t0, 0x20000000
			mem64[r0 + bt.ResSlot.va] = t0
			movi @t0, 16384
			mem64[r0 + bt.ResSlot.size] = t0
			movi @t0, (256 << 32) | (64 << 16) | 64
			mem64[r0 + bt.ResSlot.aux0] = t0
			t0 = bt.Format.D32F
			mem64[r0 + bt.ResSlot.aux1] = t0

			// Register GFX pipeline with vs_const_vec4s=4, fs_const_vec4s=4, vs_user_cbase=0 first
			addr_stack @a0, frame.pipe
			a1 = adrv.AdrenoGfxPipe.SIZE
			invoke smem.zero
			movi @t0, 0x30000000
			mem64[stack + frame.pipe + adrv.AdrenoGfxPipe.vs_gpu_va] = t0
			movi @t0, 0x30001000
			mem64[stack + frame.pipe + adrv.AdrenoGfxPipe.fs_gpu_va] = t0
			t0 = 1
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.vs_instrlen] = t0:32
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.fs_instrlen] = t0:32
			t0 = 4
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.vs_full_regs] = t0:32
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.fs_full_regs] = t0:32
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.vs_const_vec4s] = t0:32
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.fs_const_vec4s] = t0:32
			t0 = 32
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.vb_stride] = t0:32
			t0 = 4
			mem8[stack + frame.pipe + adrv.AdrenoGfxPipe.num_varyings] = t0:32
			t0 = 2
			mem8[stack + frame.pipe + adrv.AdrenoGfxPipe.num_attrs] = t0:32

			addr.near @a0, res_tbl
			a1 = bt.ResKind.PIPELINE
			addr_stack @a2, frame.h_tmp
			invoke bcore.table_alloc
			h_pipe = mem64[stack + frame.h_tmp]
			addr.near @a0, res_tbl
			a1 := h_pipe
			a2 = bt.ResKind.PIPELINE
			invoke bcore.table_get
			addr_stack @t0, frame.pipe
			mem64[r0 + bt.ResSlot.aux0] = t0
			movi @t0, adrv.GFX_TAG
			mem64[r0 + bt.ResSlot.aux1] = t0

			// --- Test A (#269): aligned LOAD_CLEAR uses A7xx RB 2D CP_BLIT + [EW7(CCU_FLUSH_COLOR), WFI] ---
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke smem.zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = h_col
			t0 = bt.LOAD_CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			mem64[stack + frame.pass + bt.Pass.depth_tex] = h_dep
			mem32[stack + frame.pass + bt.Pass.depth_load] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke adrv.begin_pass
			if r0 ~= bt.Status.OK then
				a0 = 1
				goto .fail
			end

			end_dw = mem64[stack + frame.cmd + bt.Cmd.cursor]
			end_dw >>= 2
			if end_dw <u 8 then
				a0 = 2
				goto .fail
			end

			// Verify CP_BLIT packet present and tail is [EW7(CCU_FLUSH_COLOR), WFI] (3 dwords)
			a0 = pm4r.CP_BLIT
			a1 = 1
			invoke pm4.pkt7_hdr
			a3:32 = r0:32
			addr.near @a0, ib_buf
			a1 = 0
			a2 := end_dw
			invoke find_u32
			if r0 <s 0 then
				a0 = 3
				goto .fail
			end

			a0 = pm4r.CP_WAIT_FOR_IDLE
			a1 = 0
			invoke pm4.pkt7_hdr
			mem32[stack + frame.hdr_wfi] = r0:32
			a0 = pm4r.CP_EVENT_WRITE7
			a1 = 1
			invoke pm4.pkt7_hdr
			mem32[stack + frame.hdr_ccu_c] = r0:32

			addr.near @a0, ib_buf
			t0 := end_dw
			t0 -= 3
			t0 <<= 2
			a0 += t0
			t1:32 = mem32[stack + frame.hdr_ccu_c]
			t0:32 = mem32[a0 + 0]
			if t0:32 ~= t1:32 then
				a0 = 4
				goto .fail
			end
			t0:32 = mem32[a0 + 4]
			if t0:32 ~= pm4r.CCU_FLUSH_COLOR then
				a0 = 5
				goto .fail
			end
			t1:32 = mem32[stack + frame.hdr_wfi]
			t0:32 = mem32[a0 + 8]
			if t0:32 ~= t1:32 then
				a0 = 6
				goto .fail
			end

			// --- Test A2 (#269): CP-fallback LOAD_CLEAR (unaligned pitch) still emits [WFI, EW7(CCU_INV_COL), EW7(CCU_INV_DEP), WFI] ---
			addr_stack @a0, frame.cmd
			invoke adrv.end_pass
			if r0 ~= bt.Status.OK then
				a0 = 7
				goto .fail
			end
			t0 = 0
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			// Temporarily mark color & depth pitch as non-64B-aligned (260B) to force CP_MEMCPY fallback
			addr.near @a0, res_tbl
			a1 := h_col
			a2 = bt.ResKind.TEXTURE
			invoke bcore.table_get
			movi @t0, (260 << 32) | (64 << 16) | 64
			mem64[r0 + bt.ResSlot.aux0] = t0
			addr.near @a0, res_tbl
			a1 := h_dep
			a2 = bt.ResKind.TEXTURE
			invoke bcore.table_get
			movi @t0, (260 << 32) | (64 << 16) | 64
			mem64[r0 + bt.ResSlot.aux0] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke adrv.begin_pass
			if r0 ~= bt.Status.OK then
				a0 = 8
				goto .fail
			end
			end_dw = mem64[stack + frame.cmd + bt.Cmd.cursor]
			end_dw >>= 2
			addr.near @a0, ib_buf
			t0 := end_dw
			t0 -= 6
			t0 <<= 2
			a0 += t0
			t1:32 = mem32[stack + frame.hdr_wfi]
			t0:32 = mem32[a0 + 0]
			if t0:32 ~= t1:32 then
				a0 = 3
				goto .fail
			end
			t0:32 = mem32[a0 + 20]
			if t0:32 ~= t1:32 then
				a0 = 4
				goto .fail
			end
			t1:32 = mem32[stack + frame.hdr_ccu_c]
			t0:32 = mem32[a0 + 4]
			if t0:32 ~= t1:32 then
				a0 = 5
				goto .fail
			end
			t0:32 = mem32[a0 + 8]
			if t0:32 ~= pm4r.CCU_INVALIDATE_COLOR then
				a0 = 6
				goto .fail
			end
			t0:32 = mem32[a0 + 12]
			if t0:32 ~= t1:32 then
				a0 = 7
				goto .fail
			end
			t0:32 = mem32[a0 + 16]
			if t0:32 ~= pm4r.CCU_INVALIDATE_DEPTH then
				a0 = 8
				goto .fail
			end
			// Restore 256B pitch for Test B/C draws
			addr.near @a0, res_tbl
			a1 := h_col
			a2 = bt.ResKind.TEXTURE
			invoke bcore.table_get
			movi @t0, (256 << 32) | (64 << 16) | 64
			mem64[r0 + bt.ResSlot.aux0] = t0
			addr.near @a0, res_tbl
			a1 := h_dep
			a2 = bt.ResKind.TEXTURE
			invoke bcore.table_get
			movi @t0, (256 << 32) | (64 << 16) | 64
			mem64[r0 + bt.ResSlot.aux0] = t0
			addr_stack @a0, frame.cmd
			invoke adrv.end_pass
			t0 = 0
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke adrv.begin_pass

			// --- Test B (#273): Independent Stage.VERTEX vs Stage.FRAGMENT constants ---
			t0 = 0
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			addr_stack @a0, frame.cmd
			a1 = bt.Stage.VERTEX
			addr.near @a2, vs_consts
			a3 = 16
			invoke adrv.constants
			if r0 ~= bt.Status.OK then
				a0 = 9
				goto .fail
			end
			addr_stack @a0, frame.cmd
			a1 = bt.Stage.FRAGMENT
			addr.near @a2, fs_consts
			a3 = 16
			invoke adrv.constants
			if r0 ~= bt.Status.OK then
				a0 = 10
				goto .fail
			end

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke smem.zero
			mem64[stack + frame.dr + bt.Draw.pipeline] = h_pipe
			movi @t0, 0x40000000
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke adrv.draw
			if r0 ~= bt.Status.OK then
				a0 = 11
				goto .fail
			end

			end_dw = mem64[stack + frame.cmd + bt.Cmd.cursor]
			end_dw >>= 2

			// Both VS payload (0x11111111) AND FS payload (0x22222222) MUST appear in IB!
			addr.near @a0, ib_buf
			a1 = 0
			a2 := end_dw
			movi @a3:32, 0x11111111
			invoke find_u32
			if r0 <s 0 then
				a0 = 12
				goto .fail
			end
			addr.near @a0, ib_buf
			a1 = 0
			a2 := end_dw
			movi @a3:32, 0x22222222
			invoke find_u32
			if r0 <s 0 then
				a0 = 13
				goto .fail
			end

			// --- Test C (#273): Stage.VS_BUF packs 64-bit GPU VA at c[0..1] + VS uniforms at c[2..] ---
			t0 = 2
			mem32[stack + frame.pipe + adrv.AdrenoGfxPipe.vs_user_cbase] = t0:32
			t0 = 0
			mem64[stack + frame.cmd + bt.Cmd.cursor] = t0
			addr_stack @a0, frame.cmd
			a1 = bt.Stage.VS_BUF
			movi @a2, 0x0000000344556600
			a3 = 1024
			invoke adrv.constants
			if r0 ~= bt.Status.OK then
				a0 = 14
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke adrv.draw
			if r0 ~= bt.Status.OK then
				a0 = 15
				goto .fail
			end

			end_dw = mem64[stack + frame.cmd + bt.Cmd.cursor]
			end_dw >>= 2
			addr.near @a0, ib_buf
			a1 = 0
			a2 := end_dw
			movi @a3:32, 0x44556600
			invoke find_u32
			if r0 <s 0 then
				a0 = 16
				goto .fail
			end
			idx := r0
			addr.near @a0, ib_buf
			t0 := idx
			t0 <<= 2
			a0 += t0
			// c[1] == 0x00000003, c[2] == 0x11111111 (VS uniform shifted to user_cbase=2!)
			t0:32 = mem32[a0 + 4]
			if t0:32 ~= 3 then
				a0 = 17
				goto .fail
			end
			t0:32 = mem32[a0 + 8]
			movi @t1:32, 0x11111111
			if t0:32 ~= t1:32 then
				a0 = 18
				goto .fail
			end

			a0 = 0
			sys_trap sys.SYS_EXIT
			.fail:
			sys_trap sys.SYS_EXIT
		end
	end

align 16
vs_consts: dword 0x11111111, 0x11111112, 0x11111113, 0x11111114
align 16
fs_consts: dword 0x22222222, 0x22222223, 0x22222224, 0x22222225

_text_end:
align 4096
region bss, nobits
ops_buf: reserve u8[2112]
align 16
res_tbl: reserve u8[bt.ResTable.SIZE]
align 16
res_slots: reserve u8[bt.ResSlot.SIZE * 8]
align 16
ib_buf: reserve u32[4096]
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/rt_adreno_i2a.asm" -o "$TMP/rt_adreno_i2a_a64"
chmod +x "$TMP/rt_adreno_i2a_a64"
run_a64 "$TMP/rt_adreno_i2a_a64"
echo "PASS: rt_adreno_i2a_a64 exited 0 (#273 .BRANCHSTACK + independent VS/FS constants + Stage.VS_BUF + #269 CCU invalidate verified)"

echo "ALL STD GPU/GFX 6-ABI & MRT/D32F TESTS PASSED!"
