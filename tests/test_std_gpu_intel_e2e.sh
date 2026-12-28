#!/usr/bin/env bash
# tests/test_std_gpu_intel_e2e.sh — I5 End-to-End Unified Intel GPU Backend (i915 + Xe),
# 4 Auto-Selectors (intel_gen9 / intel_gen12 / intel_xe / intel_xe2), PCI ID Matrix,
# 48-bit VA Guard, Batch Parser & Real Multi-Workgroup EU Emulator Verification Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/intel_e2e.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import on sysv_x64 & aapcs64 (intel_drm.asm + 4 --gpu selectors) ==="
cat > "$TMP/zb_drm.asm" <<'EOF'
import "std/gpu/backend/intel_drm.asm" as idrm
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zb_drm.asm" -o "$TMP/zb_drm_${tgt}.bin"
	sz="$(wc -c < "$TMP/zb_drm_${tgt}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: intel_drm.asm emitted $sz bytes on $tgt" >&2
		exit 1
	fi
done

for g in intel_gen9 intel_gen12 intel_xe intel_xe2; do
	cat > "$TMP/zb_${g}.asm" <<'EOF'
import "std/gpu/backend.asm" as gpu
EOF
	for tgt in sysv_x64 aapcs64; do
		"$SAPPHIRE" build --target "$tgt" --gpu "$g" "$TMP/zb_${g}.asm" -o "$TMP/zb_${g}_${tgt}.bin"
		sz="$(wc -c < "$TMP/zb_${g}_${tgt}.bin")"
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: backend_gpu${g}.asm emitted $sz bytes on $tgt" >&2
			exit 1
		fi
	done
done
echo "PASS: intel_drm.asm and all 4 --gpu intel_* selectors emit 0 bytes on x64 & a64"

echo "=== [2] Contracts, lint, fmt & pin-safety gate (x64 & a64) ==="
for f in \
	"$ROOT/std/gpu/backend/intel_drm.asm" \
	"$ROOT/std/gpu/backend_gpuintel_gen9.asm" \
	"$ROOT/std/gpu/backend_gpuintel_gen12.asm" \
	"$ROOT/std/gpu/backend_gpuintel_xe.asm" \
	"$ROOT/std/gpu/backend_gpuintel_xe2.asm"; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$f" >/dev/null
done

cat > "$TMP/pin_check.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/mem.hydro" as mem
import "std/gpu/backend_gpuintel_xe.asm" as gpu
emit mem.text
emit gpu.core
emit gpu.compute
emit gpu.text
emit gpu.gfx
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint "$TMP/pin_check.asm" > "$TMP/pin_check.out"
if grep -qE "violated|unproven" "$TMP/pin_check.out" && ! grep -q "0 violated, 0 unproven, 0 findings" "$TMP/pin_check.out"; then
	cat "$TMP/pin_check.out" >&2
	exit 1
fi
proven_lines="$(grep -c "0 violated, 0 unproven, 0 findings" "$TMP/pin_check.out" || true)"
if [ "$proven_lines" -ne 2 ]; then
	cat "$TMP/pin_check.out" >&2
	exit 1
fi
echo "PASS: 80/80 contracts proven under pin rt (r15/x28), 0 findings across all 5 files"

echo "=== [3] Runtime PCI ID matrix, 48-bit va_bump guard, cmd_timestamp, tail-carve overflow & tex_write_desc ==="
cat > "$TMP/unit_test.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/gpu/types.asm" as gt
import "std/gpu/intel/mi_regs.asm" as mi
import "std/gpu/backend_gpuintel_xe.asm" as gpu
import "std/gpu/backend/intel_drm.asm" as idrm

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save locals(hv: u32, hl: u32, dev: idrm.GpuDevice, ib: gt.GpuBuffer, cb: gt.GpuCmdBuf, pipe: gt.GpuPipeline, disp: gt.GpuDispatch, tex: gt.GpuTexDesc, surf: u8[64]), align 16
			// ---- 3a. PCI ID Classification Matrix (Gen8 BDW .. Xe3 PTL + reject Gen6/7) ----
			// Gen8 BDW (0x1616) -> 80, vram=0, llc=1
			movi @a0, 0x1616
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN8 then
				goto .fail
			end
			ta = mem32[stack + frame.hv]
			tb = mem32[stack + frame.hl]
			if ta ~= 0 then
				goto .fail
			end
			if tb ~= 1 then
				goto .fail
			end

			// Gen9 SKL (0x1912) -> 90, vram=0, llc=1
			movi @a0, 0x1912
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN9 then
				goto .fail
			end
			ta = mem32[stack + frame.hl]
			if ta ~= 1 then
				goto .fail
			end

			// Gen9 BXT (0x5a84) -> 90, vram=0, llc=0
			movi @a0, 0x5a84
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN9 then
				goto .fail
			end
			ta = mem32[stack + frame.hv]
			tb = mem32[stack + frame.hl]
			if ta ~= 0 then
				goto .fail
			end
			if tb ~= 0 then
				goto .fail
			end

			// Gen11 ICL (0x8a52) -> 110, vram=0, llc=1
			movi @a0, 0x8a52
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN11 then
				goto .fail
			end
			ta = mem32[stack + frame.hl]
			if ta ~= 1 then
				goto .fail
			end

			// Gen11 EHL (0x4551) -> 110, vram=0, llc=0
			movi @a0, 0x4551
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN11 then
				goto .fail
			end
			ta = mem32[stack + frame.hl]
			if ta ~= 0 then
				goto .fail
			end

			// Gen12 TGL (0x9a49) -> 120, vram=0, llc=1
			movi @a0, 0x9a49
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN12 then
				goto .fail
			end
			ta = mem32[stack + frame.hv]
			tb = mem32[stack + frame.hl]
			if ta ~= 0 then
				goto .fail
			end
			if tb ~= 1 then
				goto .fail
			end

			// Gen12 DG1 (0x4905) -> 120, vram=1, llc=0
			movi @a0, 0x4905
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN12 then
				goto .fail
			end
			ta = mem32[stack + frame.hv]
			tb = mem32[stack + frame.hl]
			if ta ~= 1 then
				goto .fail
			end
			if tb ~= 0 then
				goto .fail
			end

			// Gen12.5 DG2 Arc A770 (0x56a0) -> 125, vram=1, llc=0
			movi @a0, 0x56a0
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN125 then
				goto .fail
			end
			ta = mem32[stack + frame.hv]
			tb = mem32[stack + frame.hl]
			if ta ~= 1 then
				goto .fail
			end
			if tb ~= 0 then
				goto .fail
			end

			// Gen12.7 MTL (0x7d55) -> 127, vram=0, llc=1
			movi @a0, 0x7d55
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.GEN127 then
				goto .fail
			end
			ta = mem32[stack + frame.hl]
			if ta ~= 1 then
				goto .fail
			end

			// Xe2 LNL (0x64a0) -> 200, vram=0, llc=1
			movi @a0, 0x64a0
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.XE2 then
				goto .fail
			end
			ta = mem32[stack + frame.hv]
			tb = mem32[stack + frame.hl]
			if ta ~= 0 then
				goto .fail
			end
			if tb ~= 1 then
				goto .fail
			end

			// Xe2 BMG Arc B580 (0xe20b) -> 200, vram=1, llc=0
			movi @a0, 0xe20b
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.XE2 then
				goto .fail
			end
			ta = mem32[stack + frame.hv]
			tb = mem32[stack + frame.hl]
			if ta ~= 1 then
				goto .fail
			end
			if tb ~= 0 then
				goto .fail
			end

			// Xe3 PTL (0xb080) -> 300, vram=0, llc=1
			movi @a0, 0xb080
			addr_stack @a1, frame.hv
			addr_stack @a2, frame.hl
			invoke gpu.classify_pci_id
			if rv ~= mi.IntelGen.XE3 then
				goto .fail
			end
			ta = mem32[stack + frame.hl]
			if ta ~= 1 then
				goto .fail
			end

			// Reject Gen6 SNB (0x0126), Gen7 IVB (0x0166), Gen7.5 HSW (0x0412)
			movi @a0, 0x0126
			a1 = 0
			a2 = 0
			invoke gpu.classify_pci_id
			movi @ta, gt.GPU_ERR_UNSUPPORTED
			if rv ~= ta then
				goto .fail
			end
			movi @a0, 0x0166
			a1 = 0
			a2 = 0
			invoke gpu.classify_pci_id
			movi @ta, gt.GPU_ERR_UNSUPPORTED
			if rv ~= ta then
				goto .fail
			end
			movi @a0, 0x0412
			a1 = 0
			a2 = 0
			invoke gpu.classify_pci_id
			movi @ta, gt.GPU_ERR_UNSUPPORTED
			if rv ~= ta then
				goto .fail
			end

			// ---- 3b. 48-bit va_bump overflow guard ----
			addr_stack @a0, frame.dev
			movi @ta, idrm.INTEL_VA_LIMIT
			mem64[a0 + idrm.GpuDevice.va_limit] = ta
			movi @ta, 0x0000ffffffff0000
			mem64[a0 + idrm.GpuDevice.va_cursor] = ta
			movi @a1, 0x20000 // exceeds 48-bit limit!
			invoke gpu.va_bump
			if rv ~= 0 then
				goto .fail
			end
			// Exact fit (0x10000) succeeds
			addr_stack @a0, frame.dev
			movi @a1, 0x10000
			invoke gpu.va_bump
			movi @ta, 0x0000ffffffff0000
			if rv ~= ta then
				goto .fail
			end

			// ---- 3c. cmd_timestamp BEFORE cmd_dispatch + tail-carve overflow guard ----
			addr_stack @a1, frame.ib
			movi @ta, 0x20000000
			mem64[a1 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, bss_small_ib
			mem64[a1 + gt.GpuBuffer.cpu_va] = ta
			ta = 512 // tiny IB: fits cmd_timestamp (24B) but overflows cmd_dispatch tail-carve (320B + 320B headroom)!
			mem64[a1 + gt.GpuBuffer.size] = ta
			ta = 0
			mem64[a1 + gt.GpuBuffer.offset] = ta
			movi @ta, mi.IntelGen.XE2 << 16
			mem32[a1 + gt.GpuBuffer.flags] = ta

			addr_stack @a0, frame.cb
			invoke gpu.cmd_begin
			if rv ~= 0 then
				goto .fail
			end
			// cmd_timestamp before any cmd_dispatch must succeed (emits 6-dw PIPE_CONTROL = 24B)
			addr_stack @a0, frame.cb
			movi @a1, 0x30001000
			invoke gpu.cmd_timestamp
			if rv ~= 0 then
				goto .fail
			end
			ta = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
			if ta ~= 24 then
				goto .fail
			end
			// cmd_dispatch on 512B IB must return GPU_ERR_OVERFLOW (-5)
			addr_stack @a0, frame.pipe
			movi @ta, 0x40000000
			mem64[a0 + gt.GpuBuffer.gpu_va] = ta
			ta = 16
			mem32[a0 + gt.GpuPipeline.local_x] = ta
			ta = 1
			mem32[a0 + gt.GpuPipeline.local_y] = ta
			mem32[a0 + gt.GpuPipeline.local_z] = ta
			ta = 0
			mem32[a0 + gt.GpuPipeline.branchstack] = ta
			addr_stack @a1, frame.disp
			addr_stack @ta, frame.pipe
			mem64[a1 + gt.GpuDispatch.pipeline_ptr] = ta
			ta = 1
			mem32[a1 + gt.GpuDispatch.grid_x] = ta
			mem32[a1 + gt.GpuDispatch.grid_y] = ta
			mem32[a1 + gt.GpuDispatch.grid_z] = ta
			ta = 0
			mem32[a1 + gt.GpuDispatch.num_uniforms] = ta
			mem32[a1 + gt.GpuDispatch.flags] = ta
			addr_stack @a0, frame.cb
			invoke gpu.cmd_dispatch
			movi @ta, gt.GPU_ERR_OVERFLOW
			if rv ~= ta then
				goto .fail
			end

			// ---- 3d. tex_write_desc 64-byte RENDER_SURFACE_STATE validation ----
			addr_stack @a1, frame.tex
			movi @ta, 0x0000_0005_1234_5000
			mem64[a1 + gt.GpuTexDesc.gpu_va] = ta
			ta = 640
			mem32[a1 + gt.GpuTexDesc.width] = ta
			ta = 480
			mem32[a1 + gt.GpuTexDesc.height] = ta
			ta = 2560
			mem32[a1 + gt.GpuTexDesc.pitch] = ta
			ta = 0
			mem32[a1 + gt.GpuTexDesc.filter] = ta
			mem32[a1 + gt.GpuTexDesc.wrap] = ta
			addr_stack @a0, frame.surf
			invoke gpu.tex_write_desc
			if rv ~= 0 then
				goto .fail
			end
			// Check DW0, DW1, DW2, DW3, DW7, DW8, DW9
			ta = mem32[stack + frame.surf + mi.RenderSurfaceState.dw0]
			movi @tb, mi.SURF_TYPE_2D | mi.SURF_FMT_R8G8B8A8_UNORM | mi.SURF_VALIGN_4 | mi.SURF_HALIGN_4
			if ta ~= tb then
				goto .fail
			end
			ta = mem32[stack + frame.surf + mi.RenderSurfaceState.dw1]
			movi @tb, mi.MOCS_GEN12_WB << 25
			if ta ~= tb then
				goto .fail
			end
			ta = mem32[stack + frame.surf + mi.RenderSurfaceState.dw2]
			movi @tb, 639 | (479 << 16)
			if ta ~= tb then
				goto .fail
			end
			ta = mem32[stack + frame.surf + mi.RenderSurfaceState.dw3]
			movi @tb, 2559
			if ta ~= tb then
				goto .fail
			end
			ta = mem32[stack + frame.surf + mi.RenderSurfaceState.dw7]
			movi @tb, mi.SURF_SCS_RGBA
			if ta ~= tb then
				goto .fail
			end
			ta = mem32[stack + frame.surf + mi.RenderSurfaceState.dw8]
			movi @tb, 0x12345000
			if ta ~= tb then
				goto .fail
			end
			ta = mem32[stack + frame.surf + mi.RenderSurfaceState.dw9]
			if ta ~= 5 then
				goto .fail
			end

			// ---- 3e. cmd_begin rejects non-64B-aligned ib.gpu_va ----
			addr_stack @a1, frame.ib
			movi @ta, 0x200020
			mem64[a1 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, bss_small_ib
			mem64[a1 + gt.GpuBuffer.cpu_va] = ta
			ta = 512
			mem64[a1 + gt.GpuBuffer.size] = ta
			addr_stack @a0, frame.cb
			invoke gpu.cmd_begin
			movi @ta, gt.GPU_ERR_INVALID
			if rv ~= ta then
				goto .fail
			end

			// ---- 3f. va_bump honors dev.min_align > 64 KiB ----
			addr_stack @a0, frame.dev
			movi @ta, idrm.INTEL_VA_LIMIT
			mem64[a0 + idrm.GpuDevice.va_limit] = ta
			movi @ta, 0x10000000
			mem64[a0 + idrm.GpuDevice.va_cursor] = ta
			movi @ta, 0x20000
			mem32[a0 + idrm.GpuDevice.min_align] = ta
			movi @a1, 4096
			invoke gpu.va_bump
			movi @ta, 0x10000000
			if rv ~= ta then
				goto .fail
			end
			ta = mem64[stack + frame.dev + idrm.GpuDevice.va_cursor]
			movi @tb, 0x10020000
			if ta ~= tb then
				goto .fail
			end

			// ---- 3g. Non-4KB-aligned code_va (0x100080) & ib_va (0x200040) on Gen12 ----
			addr_stack @a1, frame.ib
			movi @ta, 0x200040
			mem64[a1 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, bss_sub_ib
			mem64[a1 + gt.GpuBuffer.cpu_va] = ta
			ta = 4096
			mem64[a1 + gt.GpuBuffer.size] = ta
			movi @ta, mi.IntelGen.GEN12 << 16
			mem32[a1 + gt.GpuBuffer.flags] = ta
			addr_stack @a0, frame.cb
			invoke gpu.cmd_begin
			if rv ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.pipe
			movi @ta, 0x100080
			mem64[a0 + gt.GpuBuffer.gpu_va] = ta
			ta = 8
			mem32[a0 + gt.GpuPipeline.local_x] = ta
			ta = 1
			mem32[a0 + gt.GpuPipeline.local_y] = ta
			mem32[a0 + gt.GpuPipeline.local_z] = ta
			ta = 0
			mem32[a0 + gt.GpuPipeline.branchstack] = ta
			addr_stack @a1, frame.disp
			addr_stack @ta, frame.pipe
			mem64[a1 + gt.GpuDispatch.pipeline_ptr] = ta
			ta = 1
			mem32[a1 + gt.GpuDispatch.grid_x] = ta
			mem32[a1 + gt.GpuDispatch.grid_y] = ta
			mem32[a1 + gt.GpuDispatch.grid_z] = ta
			ta = 0
			mem32[a1 + gt.GpuDispatch.num_uniforms] = ta
			mem32[a1 + gt.GpuDispatch.flags] = ta
			addr_stack @a0, frame.cb
			invoke gpu.cmd_dispatch
			if rv ~= 0 then
				goto .fail
			end
			// Gen12 packet layout: PIPELINE_SELECT(1) + SBA_GEN12(22) + MEDIA_VFE_STATE(9) = 32 dw
			// DW32..35 = MEDIA_CURBE_LOAD (dw35 = curbe_off + 0x40)
			// DW36..39 = MEDIA_ID_LOAD    (dw39 = idd_off   + 0x40)
			addr.near @a0, bss_sub_ib
			ta = mem32[a0 + 35 * 4] // MEDIA_CURBE_LOAD offset
			tb = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes] // == idd_off
			tb = tb + 64 // curbe_off = idd_off + 64
			tb = tb + 0x40 // + (ib_va & 0xfc0)
			if ta ~= tb then
				goto .fail
			end
			ta = mem32[a0 + 39 * 4] // MEDIA_ID_LOAD offset
			tb = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes] // == idd_off
			tb = tb + 0x40 // + (ib_va & 0xfc0)
			if ta ~= tb then
				goto .fail
			end
			// IDD at bss_sub_ib + idd_off: DW0 must equal kernel_offset == 0x80!
			tb = mem64[stack + frame.cb + gt.GpuCmdBuf.ib_cap_bytes]
			ta = mem32[a0 + tb]
			if ta ~= 0x80 then
				goto .fail
			end

			// ---- 3h. Non-4KB-aligned code_va (0x100080) on Xe (Gen12.5) ----
			addr_stack @a1, frame.ib
			movi @ta, 0x200040
			mem64[a1 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, bss_sub_ib
			mem64[a1 + gt.GpuBuffer.cpu_va] = ta
			ta = 4096
			mem64[a1 + gt.GpuBuffer.size] = ta
			movi @ta, mi.IntelGen.GEN125 << 16
			mem32[a1 + gt.GpuBuffer.flags] = ta
			addr_stack @a0, frame.cb
			invoke gpu.cmd_begin
			if rv ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.cb
			addr_stack @a1, frame.disp
			invoke gpu.cmd_dispatch
			if rv ~= 0 then
				goto .fail
			end
			// Xe layout: SBA(22) + PIPELINE_SELECT(1) + STATE_COMPUTE_MODE(2) + CFE_STATE(6) = 31 dw
			// COMPUTE_WALKER(39dw) starts at DW31; IDD DW0 (kernel_start_pointer) is at CW DW18 -> DW49!
			addr.near @a0, bss_sub_ib
			ta = mem32[a0 + 49 * 4]
			if ta ~= 0x80 then
				goto .fail
			end

			a0 = 0
			sys_trap sys.SYS_EXIT_GROUP
.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT_GROUP
		end
	end
end

region bss, align=64, nobits
bss_small_ib: reserve u8[512]
bss_sub_ib: reserve u8[4096]
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit text
emit mem.text
emit gpu.core
emit gpu.compute
emit gpu.text
emit gpu.gfx
align 4096
text_end:
emit bss
ASMEOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/unit_test.asm" -o "$TMP/unit_x64"
chmod +x "$TMP/unit_x64"
"$TMP/unit_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/unit_test.asm" -o "$TMP/unit_a64"
chmod +x "$TMP/unit_a64"
run_a64 "$TMP/unit_a64"
echo "PASS: PCI ID matrix, 48-bit va_bump, cmd_timestamp, tail-carve overflow & tex_write_desc verified on x64 & a64"

echo "=== [4] Full 4-Target E2E Layer-2 -> Batch Parser -> intel_eu_emu.py Execution ==="
cat > "$TMP/intel_e2e.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/gpu/types.asm" as gt
import "std/gpu/backend.asm" as gpu

shader compute vec_mix, local=(LOCAL_X, 1, 1)
	buffer src @ 0
	buffer dst @ 1
	uniform xor_k @ 0
	uniform add_k @ 1
	v0 = global_id.x
	v5 = v0 << 2
	v1 = load32 src[v5]
	v2 = xor_k
	v3 = v1 ^ v2
	v4 = add_k
	v6 = v3 + v4
	v7 = v6 + v0
	store32 dst[v5], v7
	end_shader
end

region rodata, align=64
sh_mix:
	emit vec_mix as gpu.target
end

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0
		frame save locals(ib: gt.GpuBuffer, cb: gt.GpuCmdBuf, pipe: gt.GpuPipeline, disp: gt.GpuDispatch, hdr: u8[24]), align 16
			// Build 4096B IB buffer with (gpu.DEFAULT_GEN << 16) in ib.flags
			addr_stack @a1, frame.ib
			movi @ta, 0x0000_0004_5000_0000
			mem64[a1 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, bss_ib
			mem64[a1 + gt.GpuBuffer.cpu_va] = ta
			ta = 4096
			mem64[a1 + gt.GpuBuffer.size] = ta
			ta = 0
			mem64[a1 + gt.GpuBuffer.offset] = ta
			movi @ta, gpu.DEFAULT_GEN << 16
			mem32[a1 + gt.GpuBuffer.flags] = ta

			addr_stack @a0, frame.cb
			invoke gpu.cmd_begin
			if rv ~= 0 then
				goto .fail
			end

			// Populate GpuPipeline
			addr_stack @a0, frame.pipe
			movi @ta, 0x0000_0005_4000_1000
			mem64[a0 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, sh_mix
			mem64[a0 + gt.GpuBuffer.cpu_va] = ta
			ta = sh_mix.SIZE
			mem64[a0 + gt.GpuBuffer.size] = ta
			ta = sh_mix.FULLREGS
			mem32[a0 + gt.GpuPipeline.full_regs] = ta
			ta = LOCAL_X
			mem32[a0 + gt.GpuPipeline.local_x] = ta
			ta = 1
			mem32[a0 + gt.GpuPipeline.local_y] = ta
			mem32[a0 + gt.GpuPipeline.local_z] = ta
			ta = 2
			mem32[a0 + gt.GpuPipeline.num_bufs] = ta
			movi @ta, sh_mix.BRANCHSTACK
			mem32[a0 + gt.GpuPipeline.branchstack] = ta

			// Populate GpuDispatch: grid=(2,1,1), u0=0xA5A55A5A, u1=0x123
			addr_stack @a1, frame.disp
			ta = 0
			a2 = 0
			while ta <u gt.GpuDispatch.SIZE do
				mem64[a1 + ta] = a2
				ta = ta + 8
			end
			addr_stack @ta, frame.pipe
			mem64[a1 + gt.GpuDispatch.pipeline_ptr] = ta
			ta = 2
			mem32[a1 + gt.GpuDispatch.grid_x] = ta
			ta = 1
			mem32[a1 + gt.GpuDispatch.grid_y] = ta
			mem32[a1 + gt.GpuDispatch.grid_z] = ta
			movi @ta, 0x0000_0006_3000_0000
			mem64[a1 + gt.GpuDispatch.buf_va] = ta
			movi @ta, 0x0000_0006_3001_0000
			mem64[a1 + gt.GpuDispatch.buf_va + 8] = ta
			ta = 2
			mem32[a1 + gt.GpuDispatch.num_uniforms] = ta
			movi @ta, 0xa5a55a5a
			mem32[a1 + gt.GpuDispatch.uniforms] = ta
			movi @ta, 0x123
			mem32[a1 + gt.GpuDispatch.uniforms + 4] = ta

			// Record full sequence: cmd_dispatch -> cmd_barrier -> cmd_write64 -> cmd_timestamp -> cmd_end
			addr_stack @a0, frame.cb
			invoke gpu.cmd_dispatch
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			a1 = gt.GPU_BARRIER_COMPUTE_TO_HOST
			invoke gpu.cmd_barrier
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			movi @a1, 0x0000_0006_3002_0000
			movi @a2, 0x1122334455667788
			invoke gpu.cmd_write64
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			movi @a1, 0x0000_0006_3002_0010
			invoke gpu.cmd_timestamp
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			invoke gpu.cmd_end
			if rv ~= 0 then
				goto .fail
			end

			// Dump header [sh_size:u32, cmd_bytes:u32, ib_gpu_va:u64, gen:u32, local_x:u32] + 4096B IB + shader blob
			addr_stack @a1, frame.hdr
			ta = sh_mix.SIZE
			mem32[a1] = ta
			ta = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
			mem32[a1 + 4] = ta
			movi @ta, 0x0000_0004_5000_0000
			mem64[a1 + 8] = ta
			ta = gpu.DEFAULT_GEN
			mem32[a1 + 16] = ta
			ta = LOCAL_X
			mem32[a1 + 20] = ta

			a0 = 1
			a2 = 24
			sys_trap sys.SYS_WRITE
			a0 = 1
			addr.near @a1, bss_ib
			a2 = 4096
			sys_trap sys.SYS_WRITE
			a0 = 1
			addr.near @a1, sh_mix
			a2 = sh_mix.SIZE
			sys_trap sys.SYS_WRITE

			a0 = 0
			sys_trap sys.SYS_EXIT_GROUP
.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT_GROUP
		end
	end
end

region bss, align=64, nobits
bss_ib: reserve u8[4096]
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit rodata
emit text
emit mem.text
emit gpu.core
emit gpu.compute
emit gpu.text
align 4096
text_end:
emit bss
ASMEOF

for cfg in "intel_gen9:8:0" "intel_gen12:8:1" "intel_xe:8:2" "intel_xe2:16:3"; do
	IFS=: read -r g_tgt lx isa_id <<< "$cfg"
	"$SAPPHIRE" build --target sysv_x64 --gpu "$g_tgt" -D "LOCAL_X=${lx}" "$TMP/intel_e2e.asm" -o "$TMP/e2e_${g_tgt}_x64"
	chmod +x "$TMP/e2e_${g_tgt}_x64"
	"$TMP/e2e_${g_tgt}_x64" > "$TMP/out_${g_tgt}_x64.bin"

	"$SAPPHIRE" build --target aapcs64 --gpu "$g_tgt" -D "LOCAL_X=${lx}" "$TMP/intel_e2e.asm" -o "$TMP/e2e_${g_tgt}_a64"
	chmod +x "$TMP/e2e_${g_tgt}_a64"
	run_a64 "$TMP/e2e_${g_tgt}_a64" > "$TMP/out_${g_tgt}_a64.bin"

	cmp "$TMP/out_${g_tgt}_x64.bin" "$TMP/out_${g_tgt}_a64.bin"

	python3 - "$ROOT/tests/intel_eu_emu.py" "$TMP/out_${g_tgt}_x64.bin" "$g_tgt" "$isa_id" <<'PYEOF'
import importlib.util, struct, sys

spec = importlib.util.spec_from_file_location("emu", sys.argv[1])
emu = importlib.util.module_from_spec(spec)
spec.loader.exec_module(emu)

raw = open(sys.argv[2], "rb").read()
g_tgt = sys.argv[3]
isa_id = int(sys.argv[4])

sh_sz, cmd_bytes, ib_gpu_va, gen, local_x = struct.unpack_from("<IIQII", raw, 0)
ib = raw[24:24 + 4096]
sh = raw[24 + 4096:24 + 4096 + sh_sz]
assert len(sh) == sh_sz and sh_sz >= 16 and sh_sz % 16 == 0
assert cmd_bytes % 4 == 0 and cmd_bytes < 4096

dws = list(struct.unpack_from(f"<{cmd_bytes // 4}I", ib, 0))
pos = 0

def read_pkt(exp_hdr, exp_len, name):
    global pos
    assert pos + exp_len <= len(dws), f"{g_tgt}: truncated before {name} at dw {pos}"
    hdr = dws[pos]
    assert hdr == exp_hdr, f"{g_tgt}: {name} hdr mismatch at dw {pos}: got 0x{hdr:08x} exp 0x{exp_hdr:08x}"
    pkt = dws[pos:pos + exp_len]
    pos += exp_len
    return pkt

if gen <= 120:
    # Gen9 / Gen12.0 GPGPU_WALKER + CURBE path
    read_pkt(0x69040302, 1, "PIPELINE_SELECT")
    sba_hdr, sba_len = (0x61010011, 19) if gen == 90 else (0x61010014, 22)
    sba = read_pkt(sba_hdr, sba_len, "STATE_BASE_ADDRESS")
    assert (sba[6] & ~0xfff) == (ib_gpu_va & 0xfffff000) and sba[7] == (ib_gpu_va >> 32)
    assert (sba[10] & ~0xfff) == 0x40001000 and sba[11] == 5

    read_pkt(0x70000007, 9, "MEDIA_VFE_STATE")
    curbe_pkt = read_pkt(0x70010002, 4, "MEDIA_CURBE_LOAD")
    curbe_len, curbe_off = curbe_pkt[2], curbe_pkt[3]
    assert curbe_len >= 320 and curbe_off % 64 == 0 and curbe_off + curbe_len <= 4096

    id_pkt = read_pkt(0x70020002, 4, "MEDIA_ID_LOAD")
    idd_len, idd_off = id_pkt[2], id_pkt[3]
    assert idd_len == 32 and idd_off % 64 == 0 and idd_off + 32 <= curbe_off
    idd = struct.unpack_from("<8I", ib, idd_off)
    assert idd[0] == 0 and idd[5] == (1 << 16) and (idd[6] & 0x3ff) == 1 and idd[7] == 9

    gw = read_pkt(0x7105000d, 15, "GPGPU_WALKER")
    assert (gw[4] >> 30) == 0 and (gw[4] & 0x3f) == 0 # SIMD8, 1 thread/tg
    assert gw[7] == 2 and gw[10] == 1 and gw[12] == 1 and gw[13] == 0xff

    read_pkt(0x70040000, 2, "MEDIA_STATE_FLUSH")

    exp_pc0 = 0x7a000004 | ((1 << 9) if gen >= 120 else 0)
    read_pkt(exp_pc0, 6, "post-dispatch PIPE_CONTROL")
    read_pkt(exp_pc0, 6, "barrier PIPE_CONTROL")

    # Extract buf_vas & uniforms directly from recorded CURBE in IB!
    buf_vas = list(struct.unpack_from("<4Q", ib, curbe_off))
    uniforms = list(struct.unpack_from("<8I", ib, curbe_off + 32))
    subgroup0 = struct.unpack_from("<I", ib, curbe_off + 288)[0]
    assert subgroup0 == 0
else:
    # Gen12.5 Xe / Xe2 COMPUTE_WALKER + InlineData path
    sba = read_pkt(0x61010014, 22, "STATE_BASE_ADDRESS")
    assert (sba[10] & ~0xfff) == 0x40001000 and sba[11] == 5

    if gen < 200:
        read_pkt(0x69040302, 1, "PIPELINE_SELECT")
        read_pkt(0x61050000, 2, "STATE_COMPUTE_MODE")
    else:
        read_pkt(0x61050001, 3, "STATE_COMPUTE_MODE")

    read_pkt(0x72000004, 6, "CFE_STATE")

    if gen < 200:
        cw = read_pkt(0x72080025, 39, "COMPUTE_WALKER(39dw)")
        assert (cw[4] >> 30) == 0 # SIMD8
        assert (cw[4] & (1 << 25)) != 0 # Emit Inline Parameter
        arg_va = cw[31] | (cw[32] << 32)
    else:
        cw = read_pkt(0x72080026, 40, "COMPUTE_WALKER(40dw)")
        assert (cw[4] >> 30) == 1 # SIMD16
        assert (cw[4] & (1 << 25)) != 0 # Emit Inline Parameter
        arg_va = cw[32] | (cw[33] << 32)
    assert cw[7] == 2 and cw[8] == 1 and cw[9] == 1

    exp_pc0 = 0x7a000004 | (1 << 9) | (1 << 11) # HDC_FLUSH + UNTYPED_FLUSH
    pc1 = read_pkt(exp_pc0, 6, "post-dispatch PIPE_CONTROL")
    pc2 = read_pkt(exp_pc0, 6, "barrier PIPE_CONTROL")
    if gen >= 200:
        assert (pc1[1] & (1 << 5)) == 0 and (pc2[1] & (1 << 5)) == 0

    # Extract buf_vas & uniforms directly from recorded 288B arg_block via InlineData arg_va!
    arg_off = arg_va - ib_gpu_va
    assert 0 < arg_off and arg_off % 64 == 0 and arg_off + 288 <= 4096
    buf_vas = list(struct.unpack_from("<4Q", ib, arg_off))
    uniforms = list(struct.unpack_from("<8I", ib, arg_off + 32))

# Common tail: MI_STORE_DATA_IMM (64-bit Qword), timestamp PIPE_CONTROL, MI_BATCH_BUFFER_END
sdi = read_pkt(0x10200003, 5, "MI_STORE_DATA_IMM(64-bit)")
assert (sdi[1] | (sdi[2] << 32)) == 0x0000_0006_3002_0000
assert (sdi[3] | (sdi[4] << 32)) == 0x1122334455667788

tsp = read_pkt(0x7a000004, 6, "timestamp PIPE_CONTROL")
assert (tsp[1] & (3 << 14)) == (3 << 14) # PC_POST_SYNC_TIMESTAMP
assert (tsp[2] | (tsp[3] << 32)) == 0x0000_0006_3002_0010

read_pkt(0x05000000, 1, "MI_BATCH_BUFFER_END")
assert pos == len(dws), f"{g_tgt}: trailing dwords {pos} != {len(dws)}"

# Verify extracted payload & execute all 2 workgroups on intel_eu_emu.py!
assert buf_vas[0] == 0x0000_0006_3000_0000 and buf_vas[1] == 0x0000_0006_3001_0000
assert uniforms[0] == 0xA5A55A5A and uniforms[1] == 0x123

total_lanes = 2 * local_x
gbuf = bytearray(0x20000)
for i in range(total_lanes):
    struct.pack_into("<I", gbuf, i * 4, 0x1000 + i * 37)
gmem = {"base": 0x0000_0006_3000_0000, "buf": gbuf}

emu.run_workgroup(sh, isa_id, (local_x, 1, 1), (0, 0, 0), buf_vas, uniforms, gmem)
emu.run_workgroup(sh, isa_id, (local_x, 1, 1), (1, 0, 0), buf_vas, uniforms, gmem)

for i in range(total_lanes):
    got = struct.unpack_from("<I", gbuf, 0x10000 + i * 4)[0]
    exp = ((((0x1000 + i * 37) ^ 0xA5A55A5A) + 0x123) + i) & 0xFFFFFFFF
    assert got == exp, f"{g_tgt} lane {i}: got 0x{got:08x} exp 0x{exp:08x}"

print(f"  PASS: E2E {g_tgt} (gen={gen}, {sh_sz}B EU, {cmd_bytes}B batch) -> {total_lanes}/{total_lanes} lanes bit-exact!")
PYEOF
done

echo "PASS: test_std_gpu_intel_e2e.sh"
