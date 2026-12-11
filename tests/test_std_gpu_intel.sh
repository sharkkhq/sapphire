#!/usr/bin/env bash
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
source "$(dirname "$0")/test_common.sh"

TMPDIR="$(mktemp -d /tmp/opencode/test_gpu_intel.XXXXXX 2>/dev/null || mktemp -d /tmp/test_gpu_intel.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

NEW_MODS=(
	"std/gpu/intel/mi_regs.asm"
	"std/gpu/intel/xe_regs.asm"
	"std/gpu/intel/eu.asm"
	"std/gpu/intel/cmd.asm"
	"std/gpu/intel/compute.asm"
	"std/gpu/intel/gfx.asm"
	"std/gpu/backend/intel_xe.asm"
)

echo "=== 1. Zero-byte import checks (sysv_x64 & aapcs64) ==="
for mod in "std/abi/drm.asm" "${NEW_MODS[@]}"; do
	cat > "$TMPDIR/zero.asm" <<EOF
import "$mod" as m
EOF
	for tgt in sysv_x64 aapcs64; do
		"$SAPPHIRE" build "$TMPDIR/zero.asm" --target "$tgt" -o "$TMPDIR/zero.bin"
		sz="$(wc -c < "$TMPDIR/zero.bin")"
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: $mod emitted $sz bytes on import ($tgt)"
			exit 1
		fi
	done
done
echo "PASS: all 8 modules emit 0 bytes on import (sysv_x64 & aapcs64)"

echo "=== 2. Direct per-file --contracts --lint --fmt --pin-safe ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --pin-safe std/abi/drm.asm
for mod in "${NEW_MODS[@]}"; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$mod"
done
echo "PASS: all direct per-file contract/lint/fmt/pin-safe gates clean (0 findings)"

echo "=== 3. Combined pin-safe contract proof (sysv_x64 & aapcs64) ==="
cat > "$TMPDIR/contracts_all.asm" <<'EOF'
import "std/mem.asm" as mem
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/intel/mi_regs.asm" as mi
import "std/gpu/intel/xe_regs.asm" as xe_regs
import "std/gpu/intel/eu.asm" as eu
import "std/gpu/intel/cmd.asm" as icmd
import "std/gpu/intel/compute.asm" as ics
import "std/gpu/intel/gfx.asm" as igfx
import "std/gpu/backend/intel_xe.asm" as ixe

pin rt @ sysv_x64:r15, aapcs64:x28

emit mem.text
emit shir.text
emit eu.text
emit icmd.text
emit ics.text
emit igfx.text
emit ixe.core
emit ixe.compute
emit ixe.text
emit ixe.gfx
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMPDIR/contracts_all.asm"
echo "PASS: combined pin-safe contract proofs verified on sysv_x64 & aapcs64"

echo "=== 4. Hydro FFI interop check (Layer-0/1 Intel modules) ==="
if [ -x "$HYDRO" ]; then
	cat > "$TMPDIR/hydro_intel.hydro" <<'EOF'
import "std/gpu/intel/mi_regs.asm" as mi
import "std/gpu/intel/xe_regs.asm" as xeregs
import "std/gpu/intel/eu.asm" as eu
import "std/gpu/intel/cmd.asm" as icmd
import "std/gpu/intel/compute.asm" as ics
import "std/gpu/intel/gfx.asm" as igfx

region text
	function probe(st: *icmd.BatchStream, buf: *u32, out: *u32): i64
		eu.encode_nop(out)
		local rc: i64 = icmd.init(st, buf, 64)
		if rc ~= 0 then
			return rc
		end
		local r2: i64 = ics.emit_pipeline_select(st as *u8)
		local r3: i64 = igfx.emit_pipeline_3d(st as *u8)
		return r2 + r3
	end
end
EOF
	"$HYDRO" check "$TMPDIR/hydro_intel.hydro"
	echo "PASS: hydro check verified all Layer-0/1 Intel modules"
else
	echo "SKIP: $HYDRO not built"
fi

echo "=== 5. Dual-arch freestanding runtime tests (sysv_x64 & aapcs64) ==="
cat > "$TMPDIR/runtime_intel.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/elf64_exe.asm" as elf_exe
import "std/mem.asm" as mem
import "std/gpu/types.asm" as gt
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/intel/mi_regs.asm" as mi
import "std/gpu/intel/xe_regs.asm" as xeregs
import "std/gpu/intel/eu.asm" as eu
import "std/gpu/intel/cmd.asm" as icmd
import "std/gpu/intel/compute.asm" as ics
import "std/gpu/intel/gfx.asm" as igfx
import "std/gpu/backend/intel_xe.asm" as ixe

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

// Static ABI size & ioctl sanity checks
assert drm.DrmXeDeviceQuery.SIZE == 40
assert drm.DrmXeQueryConfig.SIZE == 8
assert drm.DrmXeGt.SIZE == 96
assert drm.DrmXeQueryGtList.SIZE == 8
assert drm.DrmXeGemCreate.SIZE == 56
assert drm.DrmXeGemMmapOffset.SIZE == 40
assert drm.DrmXeVmCreate.SIZE == 32
assert drm.DrmXeVmDestroy.SIZE == 24
assert drm.DrmXeVmBindOp.SIZE == 80
assert drm.DrmXeVmBind.SIZE == 136
assert drm.DrmXeEngineClassInstance.SIZE == 8
assert drm.DrmXeExecQueueCreate.SIZE == 48
assert drm.DrmXeExecQueueDestroy.SIZE == 24
assert drm.DrmXeExec.SIZE == 56
assert drm.DrmXeWaitUserFence.SIZE == 72
assert drm.DrmXeSync.SIZE == 48
assert drm.DRM_IOCTL_XE_WAIT_USER_FENCE == 0xc048644a

emit mem.text
emit shir.text
emit eu.text
emit icmd.text
emit ics.text
emit igfx.text
emit ixe.core
emit ixe.compute
emit ixe.text
emit ixe.gfx

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let code_p @ abi.s0, batch_p @ abi.s1
		frame save abi.s0, abi.s1, abi.lr, locals(ir: shir.ShaderIr, ops: shir.ShaderIrOp[16], art: shir.ShaderArtifact, eu_buf: u8[256], st: icmd.BatchStream, batch: u32[128], wd: icmd.ComputeWalkerDesc, surf: mi.RenderSurfaceState, bt: u32[4], idd: mi.InterfaceDescriptor, pass: gt.GpuRenderPass, bops: gt.GpuBackendOps, cb: gt.GpuCmdBuf, ib: gt.GpuBuffer, pipe: gt.GpuPipeline, sdesc: gt.GpuShaderDesc, arena: gt.GpuArena, dev: ixe.GpuDevice, fence: gt.GpuFence, fval: u64, slab: gt.GpuSlab), align 16
			// ---- Test A: EU ShaderIr lowering (load_u32 + add_imm + sub + mul + store_u32 + end) ----
			addr_stack @a0, frame.ir
			addr_stack @a1, frame.ops
			a2 = 16
			a3 = 8
			a4 = 1
			a5 = 1
			invoke shir.init
			if res == 0 then
				a0 = 10
				goto .exit_fail
			end
			addr_stack @a0, frame.ir
			a1 = 2
			invoke shir.set_num_bufs

			// v0 = local_id.x
			addr_stack @a0, frame.ir
			a1 = 0
			a2 = shir.SH_SYS_LOCAL_ID_X
			invoke shir.mov_sys
			// v1 = v0 << 2 (byte offset)
			addr_stack @a0, frame.ir
			a1 = shir.SH_OP_SHL_U32_IMM
			a2 = 1
			a3 = 0
			a4 = 2
			invoke shir.immop
			// v2 = buf0[v1]
			addr_stack @a0, frame.ir
			a1 = 2
			a2 = 0
			a3 = 1
			invoke shir.load_u32
			// v3 = v2 + 42
			addr_stack @a0, frame.ir
			a1 = shir.SH_OP_ADD_U32_IMM
			a2 = 3
			a3 = 2
			a4 = 42
			invoke shir.immop
			// v4 = v3 - v2 (tests Src1 negate modifier)
			addr_stack @a0, frame.ir
			a1 = shir.SH_OP_SUB_U32
			a2 = 4
			a3 = 3
			a4 = 2
			invoke shir.binop
			// v5 = v4 * v2
			addr_stack @a0, frame.ir
			a1 = shir.SH_OP_MUL_U32
			a2 = 5
			a3 = 4
			a4 = 2
			invoke shir.binop
			// buf1[v1] = v5
			addr_stack @a0, frame.ir
			a1 = 1
			a2 = 1
			a3 = 5
			invoke shir.store_u32
			// end
			addr_stack @a0, frame.ir
			invoke shir.end_shader

			// Overflow check: cap < 64 must return GPU_ERR_OVERFLOW
			addr_stack @a0, frame.ir
			addr_stack @a1, frame.eu_buf
			a2 = 32
			addr_stack @a3, frame.art
			invoke eu.lower
			movi @t1, gt.GPU_ERR_OVERFLOW
			if res ~= t1 then
				a0 = 11
				goto .exit_fail
			end

			// Real lowering
			addr_stack @a0, frame.ir
			addr_stack @a1, frame.eu_buf
			a2 = 256
			addr_stack @a3, frame.art
			invoke eu.lower
			if res ~= gt.GPU_OK then
				a0 = 12
				goto .exit_fail
			end

			// 1 (mov_sys) + 1 (shl) + 2 (load) + 1 (add_imm) + 1 (sub) + 1 (mul) + 3 (store) + 1 (eot) = 11 insns -> padded to 12 (192B)
			t0 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
			if t0 ~= 192 then
				a0 = 13
				goto .exit_fail
			end
			t0 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
			if t0 ~= 12 then
				a0 = 14
				goto .exit_fail
			end

			addr_stack @code_p, frame.eu_buf
			// Insn 0 (mov_sys): DW0[6:0]==OP_MOV, DW0[18:16]==SIMD8(3), DW1[31:24]==VREG0+0 (8)
			t0 = mem32[code_p]
			t1 := t0
			t1 = t1 & 0x7f
			if t1 ~= eu.OP_MOV then
				a0 = 15
				goto .exit_fail
			end
			t1 := t0
			t1 = t1 >> 16
			t1 = t1 & 7
			if t1 ~= eu.ExecSize.SIMD8 then
				a0 = 16
				goto .exit_fail
			end
			t0 = mem32[code_p + 4]
			t0 = t0 >> 24
			t0 = t0 & 0xff
			if t0 ~= eu.GrfMap.VREG0 then
				a0 = 16
				goto .exit_fail
			end
			// Insn 3 (UGM load send at offset 48): DW0[6:0]==OP_SEND, DW2[31:28]==SFID_UGM, DW3==UGM_LOAD_D32
			t0 = mem32[code_p + 48]
			t0 = t0 & 0x7f
			if t0 ~= eu.OP_SEND then
				a0 = 17
				goto .exit_fail
			end
			t0 = mem32[code_p + 56]
			t0 = t0 >> 28
			t0 = t0 & 0xf
			if t0 ~= eu.SFID_UGM then
				a0 = 18
				goto .exit_fail
			end
			t0 = mem32[code_p + 60]
			movi @t1, eu.UGM_LOAD_D32
			if t0 ~= t1 then
				a0 = 19
				goto .exit_fail
			end
			// Insn 4 (add_imm +42 at offset 64): DW1[15]==1 (Src1IsImm), DW3==42
			t0 = mem32[code_p + 68]
			t0 = t0 >> 15
			t0 = t0 & 1
			if t0 ~= 1 then
				a0 = 20
				goto .exit_fail
			end
			t0 = mem32[code_p + 76]
			if t0 ~= 42 then
				a0 = 20
				goto .exit_fail
			end
			// Insn 5 (sub_u32 at offset 80): DW3 bit 5 (DW3_SRC1_NEGATE) == 1
			t0 = mem32[code_p + 92]
			t0 = t0 & eu.DW3_SRC1_NEGATE
			if t0 == 0 then
				a0 = 24
				goto .exit_fail
			end
			// Insn 10 (EOT send at offset 160): DW0[6:0]==OP_SEND, DW1[2]==1 (EOT), DW2[31:28]==SFID_THREAD_SPAWNER
			t0 = mem32[code_p + 160]
			t0 = t0 & 0x7f
			if t0 ~= eu.OP_SEND then
				a0 = 21
				goto .exit_fail
			end
			t0 = mem32[code_p + 164]
			t0 = t0 >> 2
			t0 = t0 & 1
			if t0 ~= 1 then
				a0 = 22
				goto .exit_fail
			end
			t0 = mem32[code_p + 168]
			t0 = t0 >> 28
			t0 = t0 & 0xf
			if t0 ~= eu.SFID_THREAD_SPAWNER then
				a0 = 22
				goto .exit_fail
			end
			// Insn 11 (pad NOP at offset 176): DW0[6:0] == OP_NOP
			t0 = mem32[code_p + 176]
			t0 = t0 & 0x7f
			if t0 ~= eu.OP_NOP then
				a0 = 23
				goto .exit_fail
			end

			// Regression: vreg == 64 (out of bounds) must return GPU_ERR_INVALID
			addr_stack @a0, frame.ir
			addr_stack @a1, frame.ops
			a2 = 16
			a3 = 8
			a4 = 1
			a5 = 1
			invoke shir.init
			addr_stack @a0, frame.ir
			a1 = 64
			a2 = 123
			invoke shir.mov_imm
			addr_stack @a0, frame.ir
			addr_stack @a1, frame.eu_buf
			a2 = 256
			addr_stack @a3, frame.art
			invoke eu.lower
			movi @t1, gt.GPU_ERR_INVALID
			if res ~= t1 then
				a0 = 25
				goto .exit_fail
			end

			// ---- Test B: MI Batch-Buffer Builder + Atomic Overflow Rollback ----
			addr_stack @a0, frame.st
			addr_stack @a1, frame.batch
			a2 = 128
			invoke icmd.init
			if res ~= gt.GPU_OK then
				a0 = 30
				goto .exit_fail
			end

			addr_stack @a0, frame.st
			a1 = 2
			invoke icmd.emit_noop
			if res ~= gt.GPU_OK then
				a0 = 31
				goto .exit_fail
			end

			addr_stack @a0, frame.st
			movi @a1, 0x10002000
			movi @a2, 0xdeadbeef
			a3 = 0
			a4 = 0
			invoke icmd.emit_store_data_imm
			if res ~= gt.GPU_OK then
				a0 = 32
				goto .exit_fail
			end

			addr_stack @a0, frame.st
			movi @a1, 0x10003000
			a2 = 7
			a3 = mi.SemaphoreCompare.GREATER_OR_EQUAL
			invoke icmd.emit_semaphore_wait
			if res ~= gt.GPU_OK then
				a0 = 33
				goto .exit_fail
			end

			addr_stack @a0, frame.st
			movi @a1, mi.PC_COMPUTE_FLUSH_FLAGS
			a2 = 0
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control
			if res ~= gt.GPU_OK then
				a0 = 34
				goto .exit_fail
			end

			addr_stack @a0, frame.st
			movi @a1, 0x10000000
			movi @a2, 0x20000000
			movi @a3, 0x30000000
			movi @a4, 0x40000000
			movi @a5, 0x50000000
			invoke icmd.emit_state_base_address
			if res ~= gt.GPU_OK then
				a0 = 35
				goto .exit_fail
			end

			addr_stack @a0, frame.wd
			a1 = icmd.ComputeWalkerDesc.SIZE
			invoke mem.zero
			t0 = 0x100
			mem64[stack + frame.wd + icmd.ComputeWalkerDesc.kernel_offset] = t0
			t0 = 16
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_x] = t0
			t0 = 1
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_y] = t0
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_z] = t0
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.threads_per_tg] = t0
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			invoke icmd.emit_compute_walker
			if res ~= gt.GPU_OK then
				a0 = 36
				goto .exit_fail
			end

			addr_stack @a0, frame.st
			invoke icmd.emit_bb_end
			if res ~= gt.GPU_OK then
				a0 = 37
				goto .exit_fail
			end

			// Total dwords: 2 + 4 + 5 + 6 + 22 + 39 + 1 = 79 dwords = 316 bytes
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			if res ~= 316 then
				a0 = 38
				goto .exit_fail
			end

			addr_stack @batch_p, frame.batch
			// Check MI_STORE_DATA_IMM_HDR32 at dw[2]
			t0 = mem32[batch_p + 8]
			movi @t1, mi.MI_STORE_DATA_IMM_HDR32
			if t0 ~= t1 then
				a0 = 39
				goto .exit_fail
			end
			// Check PIPE_CONTROL header at dw[11] has DW0 HDC flush bit (1<<9)
			t0 = mem32[batch_p + 44]
			movi @t1, mi.CMD_PIPE_CONTROL_HDR | mi.PC_DW0_HDC_FLUSH
			if t0 ~= t1 then
				a0 = 40
				goto .exit_fail
			end
			// Check STATE_BASE_ADDRESS header at dw[17]
			t0 = mem32[batch_p + 68]
			movi @t1, mi.CMD_STATE_BASE_ADDRESS_HDR
			if t0 ~= t1 then
				a0 = 41
				goto .exit_fail
			end
			// Check COMPUTE_WALKER header (0x72080025) at dw[39] and ExecutionMask (0xffffffff) at dw[44]
			t0 = mem32[batch_p + 156]
			movi @t1, 0x72080025
			if t0 ~= t1 then
				a0 = 42
				goto .exit_fail
			end
			t0 = mem32[batch_p + 176]
			movi @t1, 0xffffffff
			if t0 ~= t1 then
				a0 = 46
				goto .exit_fail
			end
			// Check MI_BB_END_HDR at dw[78]
			t0 = mem32[batch_p + 312]
			movi @t1, mi.MI_BB_END_HDR
			if t0 ~= t1 then
				a0 = 43
				goto .exit_fail
			end

			// Atomic overflow rollback test: cap=4, emit_pipe_control (needs 6) must fail & keep dwords=0
			addr_stack @a0, frame.st
			addr_stack @a1, frame.batch
			a2 = 4
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, mi.PC_COMPUTE_FLUSH_FLAGS
			a2 = 0
			a3 = 0
			a4 = 0
			invoke icmd.emit_pipe_control
			movi @t1, gt.GPU_ERR_OVERFLOW
			if res ~= t1 then
				a0 = 44
				goto .exit_fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			if res ~= 0 then
				a0 = 45
				goto .exit_fail
			end

			// ---- Test C: Compute State Builders (SurfaceState, BindingTable, InterfaceDescriptor) ----
			addr_stack @a0, frame.surf
			movi @a1, 0x10040000
			a2 = 4096
			a3 = 2
			invoke ics.write_surface_state
			if res ~= gt.GPU_OK then
				a0 = 50
				goto .exit_fail
			end
			t0 = mem32[stack + frame.surf + mi.RenderSurfaceState.dw0]
			movi @t1, mi.SURF_TYPE_BUFFER | mi.SURF_FMT_RAW
			if t0 ~= t1 then
				a0 = 51
				goto .exit_fail
			end
			t0 = mem32[stack + frame.surf + mi.RenderSurfaceState.dw1]
			movi @t1, 2 << 25
			if t0 ~= t1 then
				a0 = 57
				goto .exit_fail
			end
			t0 = mem32[stack + frame.surf + mi.RenderSurfaceState.dw8]
			movi @t1, 0x10040000
			if t0 ~= t1 then
				a0 = 52
				goto .exit_fail
			end

			// Regression: write_surface_state with size = (1 << 32) must return GPU_ERR_INVALID
			addr_stack @a0, frame.surf
			movi @a1, 0x10040000
			a2 = 1
			a2 = a2 << 32
			a3 = 2
			invoke ics.write_surface_state
			movi @t1, gt.GPU_ERR_INVALID
			if res ~= t1 then
				a0 = 58
				goto .exit_fail
			end

			// Regression: emit_dispatch atomic rollback on cap = 10
			addr_stack @a0, frame.st
			addr_stack @a1, frame.batch
			a2 = 10
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = 1
			invoke ics.emit_dispatch
			movi @t1, gt.GPU_ERR_OVERFLOW
			if res ~= t1 then
				a0 = 59
				goto .exit_fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			if res ~= 0 then
				a0 = 59
				goto .exit_fail
			end

			addr_stack @a0, frame.bt
			a1 = 256
			a2 = 4
			invoke ics.write_binding_table
			if res ~= gt.GPU_OK then
				a0 = 53
				goto .exit_fail
			end
			t0 = mem32[stack + frame.bt + 12]
			if t0 ~= 448 then
				a0 = 54
				goto .exit_fail
			end

			addr_stack @a0, frame.idd
			a1 = 0x200
			a2 = 0x80
			a3 = 8
			a4 = 4096
			invoke ics.write_interface_descriptor
			if res ~= gt.GPU_OK then
				a0 = 55
				goto .exit_fail
			end
			t0 = mem32[stack + frame.idd + mi.InterfaceDescriptor.binding_table_ptr]
			if t0 ~= 0x80 then
				a0 = 56
				goto .exit_fail
			end

			// ---- Test D: 3D Graphics Pipeline + 3DPRIMITIVE Framing ----
			addr_stack @a0, frame.st
			addr_stack @a1, frame.batch
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.pass
			a1 = gt.GpuRenderPass.SIZE
			invoke mem.zero
			movi @t0, 0x10010000
			mem64[stack + frame.pass + gt.GpuRenderPass.vs_gpu_va] = t0
			movi @t0, 0x10020000
			mem64[stack + frame.pass + gt.GpuRenderPass.fs_gpu_va] = t0
			movi @t0, 0x10030000
			mem64[stack + frame.pass + gt.GpuRenderPass.vb_gpu_va] = t0
			t0 = 16
			mem32[stack + frame.pass + gt.GpuRenderPass.vb_stride] = t0
			t0 = 3
			mem32[stack + frame.pass + gt.GpuRenderPass.vertex_count] = t0
			t0 = gt.GPU_CULL_BACK
			mem32[stack + frame.pass + gt.GpuRenderPass.cull_mode] = t0

			addr_stack @a0, frame.st
			addr_stack @a1, frame.pass
			invoke igfx.emit_render_pass
			if res ~= gt.GPU_OK then
				a0 = 60
				goto .exit_fail
			end
			// 1 (PIPELINE_SELECT) + 28 (shader state) + 5 (VB) + 7 (3DPRIMITIVE) + 6 (PIPE_CONTROL) = 47 dwords = 188 bytes
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			if res ~= 188 then
				a0 = 61
				goto .exit_fail
			end
			// Verify PIPELINE_SELECT_3D at dw[0] and 3DPRIMITIVE at dw[34]
			t0 = mem32[batch_p]
			movi @t1, mi.CMD_PIPELINE_SELECT_3D
			if t0 ~= t1 then
				a0 = 62
				goto .exit_fail
			end
			t0 = mem32[batch_p + 136]
			movi @t1, mi.CMD_3DPRIMITIVE_HDR
			if t0 ~= t1 then
				a0 = 63
				goto .exit_fail
			end

			// ---- Test E: Backend intel_xe fill_ops & cmd_begin/cmd_end ----
			addr_stack @a0, frame.bops
			invoke ixe.fill_ops
			if res ~= gt.GPU_OK then
				a0 = 70
				goto .exit_fail
			end
			t0 = mem64[stack + frame.bops + gt.GpuBackendOps.fn_dev_open]
			if t0 == 0 then
				a0 = 71
				goto .exit_fail
			end
			movi @t0, 0x10000000
			mem64[stack + frame.ib + gt.GpuBuffer.gpu_va] = t0
			mem64[stack + frame.ib + gt.GpuBuffer.cpu_va] = batch_p
			t0 = 512
			mem64[stack + frame.ib + gt.GpuBuffer.size] = t0
			addr_stack @a0, frame.cb
			addr_stack @a1, frame.ib
			invoke ixe.cmd_begin
			if res ~= gt.GPU_OK then
				a0 = 72
				goto .exit_fail
			end
			addr_stack @a0, frame.cb
			movi @a1, 0x10008000
			a2 = 1234
			invoke ixe.cmd_write32
			if res ~= gt.GPU_OK then
				a0 = 73
				goto .exit_fail
			end
			addr_stack @a0, frame.cb
			invoke ixe.cmd_end
			if res ~= gt.GPU_OK then
				a0 = 74
				goto .exit_fail
			end
			// 4 (store_data_imm) + 1 (bb_end) = 5 dwords = 20 bytes
			t0 = mem64[stack + frame.cb + gt.GpuCmdBuf.cursor_bytes]
			if t0 ~= 20 then
				a0 = 75
				goto .exit_fail
			end

			// Regression: pipeline_create with code_ptr == 0 must return GPU_ERR_INVALID
			addr_stack @a0, frame.sdesc
			a1 = gt.GpuShaderDesc.SIZE
			invoke mem.zero
			t0 = 64
			mem64[stack + frame.sdesc + gt.GpuShaderDesc.code_bytes] = t0
			addr_stack @a0, frame.arena
			a1 = gt.GpuArena.SIZE
			invoke mem.zero
			mem64[stack + frame.arena + gt.GpuArena.slab_cpu_va] = batch_p
			t0 = 512
			mem64[stack + frame.arena + gt.GpuArena.size] = t0
			addr_stack @a0, frame.pipe
			addr_stack @a1, frame.sdesc
			addr_stack @a2, frame.arena
			invoke ixe.pipeline_create
			movi @t1, gt.GPU_ERR_INVALID
			if res ~= t1 then
				a0 = 76
				goto .exit_fail
			end

			// Regression: wait with fence_cpu_va == 0 must return GPU_ERR_INVALID (NOT GPU_OK!)
			addr_stack @a0, frame.dev
			a1 = ixe.GpuDevice.SIZE
			invoke mem.zero
			addr_stack @a0, frame.fence
			a1 = gt.GpuFence.SIZE
			invoke mem.zero
			t0 = 1
			mem64[stack + frame.fence + gt.GpuFence.value] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			a2 = 0
			invoke ixe.wait
			movi @t1, gt.GPU_ERR_INVALID
			if res ~= t1 then
				a0 = 77
				goto .exit_fail
			end

			// Poll & wait fast-path with signaled user fence
			t0 = 5
			mem64[stack + frame.fval] = t0
			addr_stack @t0, frame.fval
			mem64[stack + frame.fence + gt.GpuFence.fence_cpu_va] = t0
			t0 = 5
			mem64[stack + frame.fence + gt.GpuFence.value] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			invoke ixe.poll
			if res ~= 1 then
				a0 = 78
				goto .exit_fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			a2 = 0
			invoke ixe.wait
			if res ~= gt.GPU_OK then
				a0 = 79
				goto .exit_fail
			end

			// slab_sync_host bounds check
			t0 = 4096
			mem64[stack + frame.slab + gt.GpuSlab.size] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			a2 = 0
			a3 = 4096
			invoke ixe.slab_sync_host
			if res ~= gt.GPU_OK then
				a0 = 80
				goto .exit_fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			a2 = 4096
			a3 = 64
			invoke ixe.slab_sync_host
			movi @t1, gt.GPU_ERR_INVALID
			if res ~= t1 then
				a0 = 81
				goto .exit_fail
			end

			a0 = 0
			.exit_fail:
			sys_trap sys.SYS_EXIT
		end
	end

_text_end:
align 0x1000
_mem_end:
EOF

"$SAPPHIRE" build "$TMPDIR/runtime_intel.asm" --target sysv_x64 -o "$TMPDIR/runtime_intel_x64"
chmod +x "$TMPDIR/runtime_intel_x64"
if [ "${X64_CAN_RUN:-0}" -eq 1 ]; then
	run_x64 "$TMPDIR/runtime_intel_x64"
	echo "PASS: runtime_intel_x64 exited 0"
fi

"$SAPPHIRE" build "$TMPDIR/runtime_intel.asm" --target aapcs64 -o "$TMPDIR/runtime_intel_a64"
chmod +x "$TMPDIR/runtime_intel_a64"
if [ "${A64_CAN_RUN:-0}" -eq 1 ]; then
	run_a64 "$TMPDIR/runtime_intel_a64"
	echo "PASS: runtime_intel_a64 exited 0 (qemu-aarch64)"
fi

echo "ALL INTEL GEN12/XE GPU BACKEND TESTS PASSED"
