#!/usr/bin/env bash
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
source "$(dirname "$0")/test_common.sh"

TMPDIR="$(mktemp -d /tmp/opencode/test_gpu_intel_cmd.XXXXXX 2>/dev/null || mktemp -d /tmp/test_gpu_intel_cmd.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

MODS=(
	"std/gpu/intel/cmd.hydro"
	"std/gpu/intel/compute.hydro"
	"std/gpu/intel/gfx.hydro"
)

echo "=== 1. Zero-byte import checks (sysv_x64 & aapcs64) ==="
for mod in "${MODS[@]}"; do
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
echo "PASS: cmd.asm, compute.asm, gfx.asm emit 0 bytes on import (sysv_x64 & aapcs64)"

echo "=== 2. Direct --contracts --lint --fmt --pin-safe & combined contract proof ==="
for mod in "${MODS[@]}"; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$mod"
done
cat > "$TMPDIR/prove_all.asm" <<'EOF'
import "std/gpu/intel/mi_regs.asm" as mi
import "std/gpu/intel/cmd.hydro" as icmd
import "std/gpu/intel/compute.hydro" as ics
import "std/gpu/intel/gfx.hydro" as igfx

pin rt @ sysv_x64:r15, aapcs64:x28

emit icmd.text
emit ics.text
emit igfx.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMPDIR/prove_all.asm"
echo "PASS: all contracts, lint, fmt, and pin-safe checks clean (0 findings)"

echo "=== 3. Dual-arch Gen8..Xe3 packet & descriptor generator (sysv_x64 & aapcs64) ==="
cat > "$TMPDIR/gen_packets.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/mem.hydro" as mem
import "std/gpu/types.asm" as gt
import "std/gpu/intel/mi_regs.asm" as mi
import "std/gpu/intel/cmd.hydro" as icmd
import "std/gpu/intel/compute.hydro" as ics
import "std/gpu/intel/gfx.hydro" as igfx

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

emit mem.text
emit icmd.text
emit ics.text
emit igfx.text

// Helper: write tagged record (u32 tag, u32 byte_len, u8 data[byte_len]) to stdout
write_rec:
	do
		let p_tag @ abi.arg0, p_ptr @ abi.arg1, p_len @ abi.arg2
		let ptr @ abi.s0, len @ abi.s1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, locals(hdr: u32[2]), align 16
			ptr := p_ptr
			len := p_len
			mem32[stack + frame.hdr] = p_tag
			mem32[stack + frame.hdr + 4] = p_len
			p_tag = 1
			addr_stack @p_ptr, frame.hdr
			p_len = 8
			sys_trap sys.SYS_WRITE
			p_tag = 1
			p_ptr := ptr
			p_len := len
			sys_trap sys.SYS_WRITE
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let res @ abi.ret0, t0 @ abi.t0
		let batch_p @ abi.s0
		frame save abi.s0, abi.lr, locals(st: icmd.BatchStream, batch: u32[128], sba: icmd.StateBaseAddressDesc, wd: icmd.ComputeWalkerDesc, gwd: icmd.GpgpuWalkerDesc, idd: mi.InterfaceDescriptor, surf: mi.RenderSurfaceState, pass: gt.GpuRenderPass, tbl: u32[16]), align 16
			addr_stack @batch_p, frame.batch

			// Tag 1: MI_BATCH_BUFFER_START (SECOND_LEVEL | PPGTT, unaligned VA -> masked & -4)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x10002003
			movi @a2, mi.MI_BB_START_SECOND_LEVEL | mi.MI_BB_START_PPGTT
			invoke icmd.emit_bb_start
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 1
			invoke write_rec

			// Tag 2: MI_STORE_DATA_IMM 64-bit (DW0[21] Store Qword, unaligned VA -> masked & -4)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x20003007
			movi @a2, 0xdeadbeef
			movi @a3, 0xcafebabe
			a4 = 1
			invoke icmd.emit_store_data_imm
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 2
			invoke write_rec

			// Tag 3: MI_SEMAPHORE_WAIT Gen9 (4 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x30004003
			a2 = 42
			a3 = mi.SemaphoreCompare.GREATER_OR_EQUAL
			a4 = mi.IntelGen.GEN9
			invoke icmd.emit_semaphore_wait_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 3
			invoke write_rec

			// Tag 4: MI_SEMAPHORE_WAIT Xe2 (5 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x30004003
			a2 = 42
			a3 = mi.SemaphoreCompare.EQUAL
			a4 = mi.IntelGen.XE2
			invoke icmd.emit_semaphore_wait_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 4
			invoke write_rec

			// Tag 5: PIPE_CONTROL Gen12.0 (DW0[9] HDC flush only, CS_STALL forced on inv bit)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, mi.PC_DC_FLUSH_ENABLE | mi.PC_STATE_CACHE_INV
			movi @a2, 0x40005003
			a3 = 1
			a4 = 2
			a5 = mi.IntelGen.GEN12
			invoke icmd.emit_pipe_control_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 5
			invoke write_rec

			// Tag 6: PIPE_CONTROL Gen12.5 (DW0[9] HDC + DW0[11] Untyped flush)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, mi.PC_DC_FLUSH_ENABLE | mi.PC_CONST_CACHE_INV
			movi @a2, 0x40005003
			a3 = 3
			a4 = 4
			a5 = mi.IntelGen.GEN125
			invoke icmd.emit_pipe_control_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 6
			invoke write_rec

			// Tag 7: PIPE_CONTROL Xe2 (DW0[9] + DW0[11], DW1[5] cleared, CS_STALL forced)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, mi.PC_DC_FLUSH_ENABLE | mi.PC_TEXTURE_CACHE_INV
			movi @a2, 0x40005003
			a3 = 5
			a4 = 6
			a5 = mi.IntelGen.XE2
			invoke icmd.emit_pipe_control_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 7
			invoke write_rec

			// Fill StateBaseAddressDesc with unaligned VAs to verify & -4096 masking
			movi @t0, 0x10001234
			mem64[stack + frame.sba + icmd.StateBaseAddressDesc.general_va] = t0
			movi @t0, 0x20002345
			mem64[stack + frame.sba + icmd.StateBaseAddressDesc.surface_va] = t0
			movi @t0, 0x30003456
			mem64[stack + frame.sba + icmd.StateBaseAddressDesc.dynamic_va] = t0
			movi @t0, 0x40004567
			mem64[stack + frame.sba + icmd.StateBaseAddressDesc.instruction_va] = t0
			movi @t0, 0x50005678
			mem64[stack + frame.sba + icmd.StateBaseAddressDesc.indirect_va] = t0

			// Tag 8: STATE_BASE_ADDRESS Gen8 (16 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.sba
			a2 = mi.IntelGen.GEN8
			a3 = mi.MOCS_GEN9_WB
			invoke icmd.emit_state_base_address_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 8
			invoke write_rec

			// Tag 9: STATE_BASE_ADDRESS Gen9 (19 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.sba
			a2 = mi.IntelGen.GEN9
			a3 = mi.MOCS_GEN9_WB
			invoke icmd.emit_state_base_address_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 9
			invoke write_rec

			// Tag 10: STATE_BASE_ADDRESS Gen12.5 (22 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.sba
			a2 = mi.IntelGen.GEN125
			a3 = mi.MOCS_DG2_WB
			invoke icmd.emit_state_base_address_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 10
			invoke write_rec

			// Tag 11: COMPUTE_WALKER Gen12.5 (39 dw, SIMD8, SLM=4096->3, barrier=1, arg_va!=0)
			addr_stack @a0, frame.wd
			a1 = icmd.ComputeWalkerDesc.SIZE
			invoke mem.zero
			t0 = 0x200
			mem64[stack + frame.wd + icmd.ComputeWalkerDesc.kernel_offset] = t0
			t0 = 0x80
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.binding_table_off] = t0
			t0 = 8
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_x] = t0
			t0 = 4
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_y] = t0
			t0 = 2
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_z] = t0
			t0 = 16
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_x] = t0
			t0 = 8
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_y] = t0
			t0 = 1
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_z] = t0
			t0 = mi.WALKER_SIMD8
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.simd_size] = t0
			t0 = 4096
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.slm_bytes] = t0
			t0 = 8
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.threads_per_tg] = t0
			movi @t0, 0x00001234abcd0000
			mem64[stack + frame.wd + icmd.ComputeWalkerDesc.arg_va] = t0
			t0 = 1
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.uses_barrier] = t0

			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = mi.IntelGen.GEN125
			invoke icmd.emit_compute_walker_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 11
			invoke write_rec

			// Tag 12: COMPUTE_WALKER Xe2 (40 dw, SIMD8->forced SIMT16, SLM=98304->10, barrier=1)
			movi @t0, 98304
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.slm_bytes] = t0
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = mi.IntelGen.XE2
			invoke icmd.emit_compute_walker_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 12
			invoke write_rec

			// Tag 13: COMPUTE_WALKER Xe3 (40 dw, reg_count=256 -> RPT=7 in IDD.DW2[30:26])
			t0 = 256
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.reg_count] = t0
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = mi.IntelGen.XE3
			invoke icmd.emit_compute_walker_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 13
			invoke write_rec

			// Tag 14: MEDIA_VFE_STATE (9 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			a1 = 64
			a2 = 1
			a3 = 10
			movi @a4, 0x0000100080000400
			invoke icmd.emit_media_vfe_state
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 14
			invoke write_rec

			// Tag 15: MEDIA_CURBE_LOAD (4 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			a1 = 320
			a2 = 0x100
			invoke icmd.emit_media_curbe_load
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 15
			invoke write_rec

			// Tag 16: MEDIA_INTERFACE_DESCRIPTOR_LOAD (4 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			a1 = 32
			a2 = 0x200
			invoke icmd.emit_media_id_load
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 16
			invoke write_rec

			// Tag 17: MEDIA_STATE_FLUSH (2 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			invoke icmd.emit_media_state_flush
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 17
			invoke write_rec

			// Tag 18: GPGPU_WALKER (15 dw)
			addr_stack @a0, frame.gwd
			a1 = icmd.GpgpuWalkerDesc.SIZE
			invoke mem.zero
			t0 = 0x400
			mem64[stack + frame.gwd + icmd.GpgpuWalkerDesc.indirect_va] = t0
			t0 = 2
			mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.idd_offset] = t0
			t0 = 64
			mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.indirect_len] = t0
			movi @t0, mi.WALKER_SIMD16
			mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.simd_size] = t0
			t0 = 32
			mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.grid_x] = t0
			t0 = 4
			mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.grid_y] = t0
			t0 = 2
			mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.grid_z] = t0
			t0 = 8
			mem32[stack + frame.gwd + icmd.GpgpuWalkerDesc.threads_per_tg] = t0
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.gwd
			invoke icmd.emit_gpgpu_walker
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 18
			invoke write_rec

			// Tag 19: STATE_COMPUTE_MODE Gen12.5 (2 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			a1 = mi.IntelGen.GEN125
			invoke icmd.emit_state_compute_mode
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 19
			invoke write_rec

			// Tag 20: STATE_COMPUTE_MODE Xe2 (3 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			a1 = mi.IntelGen.XE2
			invoke icmd.emit_state_compute_mode
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 20
			invoke write_rec

			// Tag 21: STATE_COMPUTE_MODE Xe3 (3 dw, VRT enabled)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			a1 = mi.IntelGen.XE3
			invoke icmd.emit_state_compute_mode
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 21
			invoke write_rec

			// Tag 22: IDD Gen8 (linear SLM 4096->1, 48-bit kernel ptr, barrier)
			addr_stack @a0, frame.idd
			movi @a1, 0x0000123400000200
			a2 = 0x80
			a3 = 8
			a4 = 4096
			movi @a5, mi.IntelGen.GEN8 | ics.IDD_FLAG_BARRIER
			invoke ics.write_interface_descriptor_gen
			if res ~= 0 then
				goto .fail
			end
			a0 = 22
			addr_stack @a1, frame.idd
			a2 = mi.InterfaceDescriptor.SIZE
			invoke write_rec

			// Tag 23: IDD Gen9 (logarithmic SLM 4096->3, CURBE=1, CrossThread=9, barrier)
			addr_stack @a0, frame.idd
			movi @a1, 0x0000567800000400
			a2 = 0xc0
			a3 = 16
			a4 = 4096
			movi @a5, mi.IntelGen.GEN9 | ics.IDD_FLAG_BARRIER
			invoke ics.write_interface_descriptor_gen
			if res ~= 0 then
				goto .fail
			end
			a0 = 23
			addr_stack @a1, frame.idd
			a2 = mi.InterfaceDescriptor.SIZE
			invoke write_rec

			// Tag 24: IDD Gen12.5 (logarithmic SLM 16384->5, barrier bit21|bit28)
			addr_stack @a0, frame.idd
			a1 = 0x800
			movi @a2, 0x10040
			a3 = 8
			movi @a4, 16384
			movi @a5, mi.IntelGen.GEN125 | ics.IDD_FLAG_BARRIER
			invoke ics.write_interface_descriptor_gen
			if res ~= 0 then
				goto .fail
			end
			a0 = 24
			addr_stack @a1, frame.idd
			a2 = mi.InterfaceDescriptor.SIZE
			invoke write_rec

			// Tag 25: IDD Xe2 (logarithmic SLM 131072->11, barrier bit28 only)
			addr_stack @a0, frame.idd
			a1 = 0x800
			movi @a2, 0x10040
			a3 = 8
			movi @a4, 131072
			movi @a5, mi.IntelGen.XE2 | ics.IDD_FLAG_BARRIER
			invoke ics.write_interface_descriptor_gen
			if res ~= 0 then
				goto .fail
			end
			a0 = 25
			addr_stack @a1, frame.idd
			a2 = mi.InterfaceDescriptor.SIZE
			invoke write_rec

			// Tag 26: IDD Xe3 (DW2[30:26] = 3 default 128 GRFs)
			addr_stack @a0, frame.idd
			a1 = 0x800
			a2 = 0x40
			a3 = 4
			a4 = 8192
			a5 = mi.IntelGen.XE3
			invoke ics.write_interface_descriptor_gen
			if res ~= 0 then
				goto .fail
			end
			a0 = 26
			addr_stack @a1, frame.idd
			a2 = mi.InterfaceDescriptor.SIZE
			invoke write_rec

			// Tag 27: 3DSTATE_DEPTH_BUFFER Gen8 (8 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x60000000
			a2 = 640
			a3 = 480
			a4 = mi.IntelGen.GEN8
			a5 = mi.MOCS_GEN9_WB
			invoke igfx.emit_depth_buffer_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 27
			invoke write_rec

			// Tag 28: 3DSTATE_DEPTH_BUFFER Gen12.0 (8 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x60000000
			a2 = 640
			a3 = 480
			a4 = mi.IntelGen.GEN12
			a5 = mi.MOCS_GEN12_WB
			invoke igfx.emit_depth_buffer_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 28
			invoke write_rec

			// Tag 29: 3DSTATE_DEPTH_BUFFER Gen12.5 (10 dw, TILE4)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x60000000
			a2 = 1920
			a3 = 1080
			a4 = mi.IntelGen.GEN125
			a5 = mi.MOCS_DG2_WB
			invoke igfx.emit_depth_buffer_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 29
			invoke write_rec

			// Tag 30: 3DSTATE_DEPTH_BUFFER Xe2 (8 dw, TILE4)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x60000000
			a2 = 1920
			a3 = 1080
			a4 = mi.IntelGen.XE2
			a5 = mi.MOCS_XE2_WB
			invoke igfx.emit_depth_buffer_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 30
			invoke write_rec

			// Tag 31: RENDER_SURFACE_STATE via write_rt_surface_state
			addr_stack @a0, frame.pass
			a1 = gt.GpuRenderPass.SIZE
			invoke mem.zero
			movi @t0, 0x70000000
			mem64[stack + frame.pass + gt.GpuRenderPass.color_gpu_va] = t0
			t0 = 1280
			mem32[stack + frame.pass + gt.GpuRenderPass.width] = t0
			t0 = 720
			mem32[stack + frame.pass + gt.GpuRenderPass.height] = t0
			t0 = gt.GPU_COLOR_RGBA8
			mem32[stack + frame.pass + gt.GpuRenderPass.color_swap] = t0
			addr_stack @a0, frame.surf
			addr_stack @a1, frame.pass
			invoke igfx.write_rt_surface_state
			if res ~= 0 then
				goto .fail
			end
			a0 = 31
			addr_stack @a1, frame.surf
			a2 = mi.RenderSurfaceState.SIZE
			invoke write_rec

			// Tag 32: emit_shader_state_gen Gen12.5 (30 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x1000
			movi @a2, 0x2000
			a3 = gt.GPU_CULL_BACK
			a4 = mi.IntelGen.GEN125
			invoke igfx.emit_shader_state_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 32
			invoke write_rec

			// Tag 33: emit_shader_state_gen Xe2 (30 dw, PS DW1[0]=1, DW1[1]=0, DW6[0]=0)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			movi @a1, 0x1000
			movi @a2, 0x2000
			a3 = gt.GPU_CULL_FRONT
			a4 = mi.IntelGen.XE2
			invoke igfx.emit_shader_state_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 33
			invoke write_rec

			// Tag 34: emit_dispatch_gen Gen12.5 (1+2+6+39+6 = 54 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = 1
			a3 = mi.IntelGen.GEN125
			invoke ics.emit_dispatch_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 34
			invoke write_rec

			// Tag 35: emit_dispatch_gen Xe2 (0+3+6+40+6 = 55 dw, NO PIPELINE_SELECT)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = 1
			a3 = mi.IntelGen.XE2
			invoke ics.emit_dispatch_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 35
			invoke write_rec

			// Tag 36: mocs_for_gen / pat_for_gen / slm_enum_for_gen table
			a0 = mi.IntelGen.GEN8
			invoke ics.mocs_for_gen
			mem32[stack + frame.tbl + 0] = res
			a0 = mi.IntelGen.GEN9
			invoke ics.mocs_for_gen
			mem32[stack + frame.tbl + 4] = res
			a0 = mi.IntelGen.GEN125
			invoke ics.mocs_for_gen
			mem32[stack + frame.tbl + 8] = res
			a0 = mi.IntelGen.GEN127
			invoke ics.mocs_for_gen
			mem32[stack + frame.tbl + 12] = res
			a0 = mi.IntelGen.XE2
			invoke ics.mocs_for_gen
			mem32[stack + frame.tbl + 16] = res
			a0 = mi.IntelGen.GEN127
			invoke ics.pat_for_gen
			mem32[stack + frame.tbl + 20] = res
			a0 = mi.IntelGen.XE2
			invoke ics.pat_for_gen
			mem32[stack + frame.tbl + 24] = res
			a0 = 0
			a1 = mi.IntelGen.GEN125
			invoke ics.slm_enum_for_gen
			mem32[stack + frame.tbl + 28] = res
			a0 = 1024
			a1 = mi.IntelGen.GEN125
			invoke ics.slm_enum_for_gen
			mem32[stack + frame.tbl + 32] = res
			a0 = 4096
			a1 = mi.IntelGen.GEN8
			invoke ics.slm_enum_for_gen
			mem32[stack + frame.tbl + 36] = res
			a0 = 4096
			a1 = mi.IntelGen.GEN9
			invoke ics.slm_enum_for_gen
			mem32[stack + frame.tbl + 40] = res
			movi @a0, 65536
			a1 = mi.IntelGen.GEN125
			invoke ics.slm_enum_for_gen
			mem32[stack + frame.tbl + 44] = res
			movi @a0, 98304
			a1 = mi.IntelGen.XE2
			invoke ics.slm_enum_for_gen
			mem32[stack + frame.tbl + 48] = res
			movi @a0, 131072
			a1 = mi.IntelGen.XE2
			invoke ics.slm_enum_for_gen
			mem32[stack + frame.tbl + 52] = res
			a0 = 36
			addr_stack @a1, frame.tbl
			a2 = 56
			invoke write_rec

			// Tag 37: Partial (8,1,1) Xe2 COMPUTE_WALKER (DW5=0x000000ff, SIMD8->SIMT16 promotes threads 3->1)
			addr_stack @a0, frame.wd
			a1 = icmd.ComputeWalkerDesc.SIZE
			invoke mem.zero
			t0 = 0x200
			mem64[stack + frame.wd + icmd.ComputeWalkerDesc.kernel_offset] = t0
			t0 = 8
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_x] = t0
			t0 = 1
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_y] = t0
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_z] = t0
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_x] = t0
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_y] = t0
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.grid_z] = t0
			t0 = mi.WALKER_SIMD8
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.simd_size] = t0
			t0 = 3
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.threads_per_tg] = t0
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = mi.IntelGen.XE2
			invoke icmd.emit_compute_walker_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 37
			invoke write_rec

			// Tag 38: Partial (5,1,1) Gen12.5 COMPUTE_WALKER (DW5=0x0000001f)
			t0 = 5
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.local_x] = t0
			t0 = 1
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.threads_per_tg] = t0
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = mi.IntelGen.GEN125
			invoke icmd.emit_compute_walker_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 38
			invoke write_rec

			// Tag 39: Xe3 COMPUTE_WALKER reg_count=116 -> round-up RPT=3 (128 GRFs, NOT 2!)
			t0 = 116
			mem32[stack + frame.wd + icmd.ComputeWalkerDesc.reg_count] = t0
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.wd
			a2 = mi.IntelGen.XE3
			invoke icmd.emit_compute_walker_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 39
			invoke write_rec

			// Tag 40: Xe3 write_interface_descriptor_gen reg_count=116 -> round-up RPT=3 (128 GRFs)
			addr_stack @a0, frame.idd
			a1 = 0x800
			a2 = 0x40
			a3 = 4
			a4 = 8192
			movi @a5, mi.IntelGen.XE3 | (116 << ics.IDD_REG_COUNT_SHIFT)
			invoke ics.write_interface_descriptor_gen
			if res ~= 0 then
				goto .fail
			end
			a0 = 40
			addr_stack @a1, frame.idd
			a2 = mi.InterfaceDescriptor.SIZE
			invoke write_rec

			// Prepare GpuRenderPass with width=100 (tests 128B Tile4 depth pitch: 400 -> 512 -> 511)
			addr_stack @a0, frame.pass
			a1 = gt.GpuRenderPass.SIZE
			invoke mem.zero
			movi @t0, 0x70000000
			mem64[stack + frame.pass + gt.GpuRenderPass.color_gpu_va] = t0
			t0 = 100
			mem32[stack + frame.pass + gt.GpuRenderPass.width] = t0
			t0 = 64
			mem32[stack + frame.pass + gt.GpuRenderPass.height] = t0
			movi @t0, 0x60000000
			mem64[stack + frame.pass + gt.GpuRenderPass.depth_gpu_va] = t0
			movi @t0, 0x1000
			mem64[stack + frame.pass + gt.GpuRenderPass.vs_gpu_va] = t0
			movi @t0, 0x2000
			mem64[stack + frame.pass + gt.GpuRenderPass.fs_gpu_va] = t0
			t0 = gt.GPU_CULL_BACK
			mem32[stack + frame.pass + gt.GpuRenderPass.cull_mode] = t0
			movi @t0, 0x80000000
			mem64[stack + frame.pass + gt.GpuRenderPass.vb_gpu_va] = t0
			t0 = 16
			mem32[stack + frame.pass + gt.GpuRenderPass.vb_stride] = t0
			t0 = 3
			mem32[stack + frame.pass + gt.GpuRenderPass.vertex_count] = t0
			t0 = gt.GPU_COLOR_RGBA8
			mem32[stack + frame.pass + gt.GpuRenderPass.color_swap] = t0

			// Tag 41: emit_render_pass_gen Gen12.5 (1 + 10 + 30 + 4 + 5 + 7 + 6 = 63 dw)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.pass
			a2 = mi.IntelGen.GEN125
			invoke igfx.emit_render_pass_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 41
			invoke write_rec

			// Tag 42: emit_render_pass_gen Xe2 (0 + 8 + 30 + 4 + 5 + 7 + 6 = 60 dw, NO PIPELINE_SELECT)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.pass
			a2 = mi.IntelGen.XE2
			invoke igfx.emit_render_pass_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 42
			invoke write_rec

			// Tag 43: emit_render_pass_gen Xe3 (60 dw, VS/PS DW3 == 3, 128B Tile4 depth pitch)
			addr_stack @a0, frame.st
			a1 := batch_p
			a2 = 128
			invoke icmd.init
			addr_stack @a0, frame.st
			addr_stack @a1, frame.pass
			a2 = mi.IntelGen.XE3
			invoke igfx.emit_render_pass_gen
			if res ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.st
			invoke icmd.len_bytes
			a2 := res
			a1 := batch_p
			a0 = 43
			invoke write_rec

			a0 = 0
			sys_trap sys.SYS_EXIT
			.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT
		end
	end

_text_end:
align 0x1000
_mem_end:
EOF

"$SAPPHIRE" build "$TMPDIR/gen_packets.asm" --target sysv_x64 -o "$TMPDIR/gen_x64"
chmod +x "$TMPDIR/gen_x64"
run_x64 "$TMPDIR/gen_x64" > "$TMPDIR/dump_x64.bin"

"$SAPPHIRE" build "$TMPDIR/gen_packets.asm" --target aapcs64 -o "$TMPDIR/gen_a64"
chmod +x "$TMPDIR/gen_a64"
if [ "${A64_CAN_RUN:-0}" -eq 1 ]; then
	run_a64 "$TMPDIR/gen_a64" > "$TMPDIR/dump_a64.bin"
	cmp "$TMPDIR/dump_x64.bin" "$TMPDIR/dump_a64.bin"
	echo "PASS: sysv_x64 and aapcs64 packet dumps are 100% byte-identical ($(wc -c < "$TMPDIR/dump_x64.bin") bytes)"
else
	echo "PASS: sysv_x64 packet dump generated ($(wc -c < "$TMPDIR/dump_x64.bin") bytes; qemu-aarch64 unavailable)"
fi

echo "=== 4. Mesa GenXML field-by-field silicon oracle (gen80..xe3) ==="
python3 - "$TMPDIR/dump_x64.bin" <<'PY'
import os, struct, sys, xml.etree.ElementTree as ET

dump_path = sys.argv[1]
raw = open(dump_path, "rb").read()
recs = {}
off = 0
while off < len(raw):
    tag, blen = struct.unpack_from("<II", raw, off)
    off += 8
    dws = struct.unpack_from(f"<{blen // 4}I", raw, off)
    off += blen
    recs[tag] = dws

GENXML_DIR = "/tmp/opencode/mesa-intel/src/intel/genxml"
HAVE_GENXML = os.path.isdir(GENXML_DIR) and os.path.exists(os.path.join(GENXML_DIR, "xe3.xml"))

cache = {}
def load_genxml(fname):
    if fname in cache:
        return cache[fname]
    root = ET.parse(os.path.join(GENXML_DIR, fname)).getroot()
    items = {"instruction": {}, "struct": {}}
    for imp in root.findall("import"):
        sub = load_genxml(imp.attrib["name"])
        for k in items:
            items[k].update(sub[k])
    for k in items:
        for el in root.findall(k):
            items[k][el.attrib["name"]] = el
    cache[fname] = items
    return items

def extract_bits(dws, dw, hi, lo):
    if hi < 32:
        return (dws[dw] >> lo) & ((1 << (hi - lo + 1)) - 1)
    # Multi-dword field (e.g. 47:10 or 63:2 or 63:0)
    val64 = dws[dw] | (dws[dw + 1] << 32)
    return (val64 >> lo) & ((1 << (hi - lo + 1)) - 1)

def get_field(gen, kind, name, field_name, dws, base_dw=0):
    el = load_genxml(f"{gen}.xml")[kind][name]
    for f in el.findall("field"):
        if f.attrib.get("name") == field_name:
            dw = int(f.attrib["dword"]) + base_dw
            hi, lo = map(int, f.attrib["bits"].split(":"))
            return extract_bits(dws, dw, hi, lo)
    raise KeyError(f"{gen} {kind} {name} missing field {field_name}")

def verify_header(gen, inst_name, dws, base_dw=0, allow_len=None):
    el = load_genxml(f"{gen}.xml")["instruction"][inst_name]
    exp_len = allow_len if allow_len is not None else int(el.attrib["length"])
    if base_dw == 0:
        assert len(dws) == exp_len, f"{gen} {inst_name}: got {len(dws)} dw, expected {exp_len}"
    for f in el.findall("field"):
        if int(f.attrib["dword"]) == 0 and "default" in f.attrib:
            if allow_len is not None and f.attrib["name"] == "DWord Length":
                exp = allow_len - int(el.attrib.get("bias", "2"))
            else:
                exp = int(f.attrib["default"], 0)
            hi, lo = map(int, f.attrib["bits"].split(":"))
            got = extract_bits(dws, base_dw, hi, lo)
            assert got == exp, f"{gen} {inst_name} DW0.{f.attrib['name']}: got {got:#x}, expected {exp:#x}"

checks = 0
def check(cond, msg):
    global checks
    assert cond, f"FAIL: {msg}"
    checks += 1

# Always verify exact hardware values (works with or without GenXML on disk)
check(recs[1] == (0x18c00101, 0x10002000, 0), f"tag 1 BB_START: {recs[1]}")
check(recs[2] == (0x10200003, 0x20003004, 0, 0xdeadbeef, 0xcafebabe), f"tag 2 STORE_DATA_IMM64: {recs[2]}")
check(recs[3] == (0x0e009002, 42, 0x30004000, 0), f"tag 3 SEMAPHORE_WAIT Gen9: {recs[3]}")
check(recs[4] == (0x0e00c003, 42, 0x30004000, 0, 0), f"tag 4 SEMAPHORE_WAIT Xe2: {recs[4]}")
check(recs[5][0] == 0x7a000204 and recs[5][1] == ((1<<5)|(1<<2)|(1<<20)) and recs[5][2] == 0x40005000, f"tag 5 PC Gen12: {recs[5]}")
check(recs[6][0] == 0x7a000a04 and recs[6][1] == ((1<<5)|(1<<3)|(1<<20)), f"tag 6 PC Gen12.5: {recs[6]}")
check(recs[7][0] == 0x7a000a04 and recs[7][1] == ((1<<10)|(1<<20)), f"tag 7 PC Xe2: {recs[7]}")
check(len(recs[8]) == 16 and recs[8][0] == 0x6101000e and recs[8][1] == (0x10001000 | (2<<5) | 1) and recs[8][3] == (2<<17), f"tag 8 SBA Gen8")
check(len(recs[9]) == 19 and recs[9][0] == 0x61010011, f"tag 9 SBA Gen9")
check(len(recs[10]) == 22 and recs[10][0] == 0x61010014 and recs[10][1] == (0x10001000 | (3<<5) | 1) and recs[10][3] == (3<<17), f"tag 10 SBA Gen12.5")
check(len(recs[11]) == 39 and recs[11][0] == 0x72080025 and recs[11][4] == ((1<<29)|(7<<26)|(1<<25)) and recs[11][5] == 0xff and recs[11][18] == 0x200 and recs[11][22] == 0x80 and recs[11][23] == (8 | (3<<16) | (1<<21) | (1<<28)) and recs[11][31] == 0xabcd0000 and recs[11][32] == 0x1234, f"tag 11 WALKER Gen12.5")
check(len(recs[12]) == 40 and recs[12][0] == 0x72080026 and recs[12][4] == ((1<<30)|(1<<17)|(1<<29)|(7<<26)|(1<<25)) and recs[12][5] == 0xffff and recs[12][18] == 0 and recs[12][19] == 0x200 and recs[12][24] == (4 | (10<<16) | (1<<28)) and recs[12][32] == 0xabcd0000 and recs[12][33] == 0x1234, f"tag 12 WALKER Xe2")
check(len(recs[13]) == 40 and recs[13][21] == (7 << 26), f"tag 13 WALKER Xe3 RPT")
check(len(recs[14]) == 9 and recs[14][0] == 0x70000007 and recs[14][1] == 0x80000400 and recs[14][2] == 0x1000 and recs[14][3] == ((64<<16)|(1<<8)) and recs[14][5] == ((2<<16)|10), f"tag 14 VFE")
check(len(recs[15]) == 4 and recs[15][0] == 0x70010002 and recs[15][2] == 320 and recs[15][3] == 0x100, f"tag 15 CURBE_LOAD")
check(len(recs[16]) == 4 and recs[16][0] == 0x70020002 and recs[16][2] == 32 and recs[16][3] == 0x200, f"tag 16 ID_LOAD")
check(len(recs[17]) == 2 and recs[17][0] == 0x70040000 and recs[17][1] == 0, f"tag 17 STATE_FLUSH")
check(len(recs[18]) == 15 and recs[18][0] == 0x7105000d and recs[18][1] == 2 and recs[18][2] == 64 and recs[18][3] == 0x400 and recs[18][4] == ((1<<30)|7) and recs[18][7] == 32 and recs[18][10] == 4 and recs[18][12] == 2 and recs[18][13] == 0xffffffff and recs[18][14] == 0xffffffff, f"tag 18 GPGPU_WALKER")
check(recs[19] == (0x61050000, 0), f"tag 19 SCM Gen12.5")
check(recs[20] == (0x61050001, 0, 0), f"tag 20 SCM Xe2")
check(recs[21] == (0x61050001, (1<<26)|(1<<10), 0), f"tag 21 SCM Xe3 VRT")
check(recs[22] == (0x200, 0x1234, 0, 0, 0x80, 1<<16, 8|(1<<16)|(1<<21), 9), f"tag 22 IDD Gen8")
check(recs[23] == (0x400, 0x5678, 0, 0, 0xc0, 1<<16, 16|(3<<16)|(1<<21), 9), f"tag 23 IDD Gen9")
check(recs[24] == (0x800, 0, 0, 0, 0x10040, 8|(5<<16)|(1<<21)|(1<<28), 0, 0), f"tag 24 IDD Gen12.5")
check(recs[25] == (0x800, 0, 0, 0, 0x10040, 8|(11<<16)|(1<<28), 0, 0), f"tag 25 IDD Xe2")
check(recs[26] == (0x800, 0, 3<<26, 0, 0x40, 4|(4<<16), 0, 0), f"tag 26 IDD Xe3")
check(len(recs[27]) == 8 and recs[27][0] == 0x78050006 and ((recs[27][1] >> 18) & 7) == 1 and recs[27][4] == ((639<<4)|(479<<18)) and recs[27][5] == (2<<1) and recs[27][6] == 0, f"tag 27 DEPTH Gen8")
check(len(recs[28]) == 8 and recs[28][0] == 0x78050006 and ((recs[28][1] >> 24) & 7) == 1 and recs[28][4] == ((639<<1)|(479<<17)) and recs[28][5] == (2<<1) and recs[28][6] == 0, f"tag 28 DEPTH Gen12")
check(len(recs[29]) == 10 and recs[29][0] == 0x78050008 and ((recs[29][1] >> 24) & 7) == 1 and recs[29][4] == ((1919<<1)|(1079<<17)) and recs[29][5] == (3<<1) and recs[29][6] == (3<<30), f"tag 29 DEPTH Gen12.5")
check(len(recs[30]) == 8 and recs[30][0] == 0x78050006 and ((recs[30][1] >> 24) & 7) == 1 and recs[30][4] == ((1919<<1)|(1079<<17)) and recs[30][5] == (3<<1) and recs[30][6] == (3<<30), f"tag 30 DEPTH Xe2")
check(recs[31][0] == ((1<<29)|(0xc7<<18)|(1<<16)|(1<<14)) and recs[31][1] == (2<<25) and recs[31][2] == ((719<<16)|1279) and recs[31][3] == (1280*4 - 1) and recs[31][7] == 0x09770000 and recs[31][8] == 0x70000000, f"tag 31 RT SURF: {recs[31]}")
check(len(recs[32]) == 30 and recs[32][16] == 0x7820000a and recs[32][17] == 0x2000 and recs[32][22] == 1 and recs[32][28] == 0x784f0000 and recs[32][29] == (1<<31), f"tag 32 SHADER Gen12.5")
check(len(recs[33]) == 30 and recs[33][16] == 0x7820000a and recs[33][17] == 0x2001 and recs[33][22] == 0 and recs[33][28] == 0x784f0000 and recs[33][29] == (1<<31), f"tag 33 SHADER Xe2")
check(len(recs[34]) == 54 and recs[34][0] == 0x69040302 and recs[34][1] == 0x61050000 and recs[34][3] == 0x72000004 and recs[34][9] == 0x72080025 and recs[34][48] == 0x7a000a04, f"tag 34 DISPATCH Gen12.5")
check(len(recs[35]) == 55 and recs[35][0] == 0x61050001 and recs[35][3] == 0x72000004 and recs[35][9] == 0x72080026 and recs[35][49] == 0x7a000a04, f"tag 35 DISPATCH Xe2")
check(recs[36] == (0x3c, 2, 3, 2, 3, 3, 1, 0, 1, 1, 3, 7, 10, 11), f"tag 36 helper tables: {recs[36]}")
check(len(recs[37]) == 40 and recs[37][5] == 0x000000ff and (recs[37][24] & 0x3ff) == 1, f"tag 37 partial (8,1,1) Xe2 WALKER: dw5={recs[37][5]:#x} thr={recs[37][24]&0x3ff}")
check(len(recs[38]) == 39 and recs[38][5] == 0x0000001f, f"tag 38 partial (5,1,1) Gen12.5 WALKER: dw5={recs[38][5]:#x}")
check(len(recs[39]) == 40 and recs[39][21] == (3 << 26), f"tag 39 Xe3 WALKER reg_count=116 round-up: dw21={recs[39][21]:#x}")
check(recs[40] == (0x800, 0, 3 << 26, 0, 0x40, 4 | (4 << 16), 0, 0), f"tag 40 Xe3 IDD reg_count=116 round-up: {recs[40]}")
check(len(recs[41]) == 63 and recs[41][0] == 0x69040300 and recs[41][1] == 0x78050008 and (recs[41][2] & 0x3ffff) == 511 and recs[41][11] == 0x78100007 and recs[41][27] == 0x7820000a and recs[41][41] == 0x78230000 and recs[41][45] == 0x78080003 and recs[41][50] == 0x7b000005 and recs[41][57] == 0x7a000a04, f"tag 41 render_pass Gen12.5")
check(len(recs[42]) == 60 and recs[42][0] == 0x78050006 and (recs[42][1] & 0x3ffff) == 511 and recs[42][8] == 0x78100007 and recs[42][24] == 0x7820000a and recs[42][25] == 0x2001 and recs[42][38] == 0x78230000 and recs[42][47] == 0x7b000005 and recs[42][54] == 0x7a000a04, f"tag 42 render_pass Xe2")
check(len(recs[43]) == 60 and recs[43][0] == 0x78050006 and (recs[43][1] & 0x3ffff) == 511 and recs[43][8] == 0x78100007 and recs[43][11] == 3 and recs[43][24] == 0x7820000a and recs[43][25] == 0x2001 and recs[43][27] == 3, f"tag 43 render_pass Xe3")

if HAVE_GENXML:
    # Full XML-driven verification directly against upstream Mesa GenXML definitions
    verify_header("gen125", "MI_BATCH_BUFFER_START", recs[1])
    check(get_field("gen125", "instruction", "MI_BATCH_BUFFER_START", "Second Level Batch Buffer", recs[1]) == 1, "xml BB_START second level")
    check(get_field("gen125", "instruction", "MI_BATCH_BUFFER_START", "Address Space Indicator", recs[1]) == 1, "xml BB_START PPGTT")
    check(get_field("gen125", "instruction", "MI_BATCH_BUFFER_START", "Batch Buffer Start Address", recs[1]) == (0x10002000 >> 2), "xml BB_START addr")

    verify_header("gen125", "MI_STORE_DATA_IMM", recs[2], allow_len=5)
    check(get_field("gen125", "instruction", "MI_STORE_DATA_IMM", "Store Qword", recs[2]) == 1, "xml SDI Store Qword")
    check(get_field("gen125", "instruction", "MI_STORE_DATA_IMM", "Address", recs[2]) == (0x20003004 >> 2), "xml SDI addr")

    verify_header("gen90", "MI_SEMAPHORE_WAIT", recs[3])
    check(get_field("gen90", "instruction", "MI_SEMAPHORE_WAIT", "Compare Operation", recs[3]) == 1, "xml SEM_WAIT Gen9 cmp")
    verify_header("xe2", "MI_SEMAPHORE_WAIT", recs[4])
    check(get_field("xe2", "instruction", "MI_SEMAPHORE_WAIT", "Compare Operation", recs[4]) == 4, "xml SEM_WAIT Xe2 cmp")

    verify_header("gen120", "PIPE_CONTROL", recs[5])
    check(get_field("gen120", "instruction", "PIPE_CONTROL", "HDC Pipeline Flush Enable", recs[5]) == 1, "xml PC Gen12 HDC")
    check(get_field("gen120", "instruction", "PIPE_CONTROL", "Command Streamer Stall Enable", recs[5]) == 1, "xml PC Gen12 CS_STALL")

    verify_header("gen125", "PIPE_CONTROL", recs[6])
    check(get_field("gen125", "instruction", "PIPE_CONTROL", "HDC Pipeline Flush Enable", recs[6]) == 1, "xml PC Gen12.5 HDC")
    check(get_field("gen125", "instruction", "PIPE_CONTROL", "Untyped Data Port Cache Flush Enable", recs[6]) == 1, "xml PC Gen12.5 Untyped")

    verify_header("xe2", "PIPE_CONTROL", recs[7])
    check(get_field("xe2", "instruction", "PIPE_CONTROL", "Untyped Data Port Cache Flush Enable", recs[7]) == 1, "xml PC Xe2 Untyped")
    check(get_field("xe2", "instruction", "PIPE_CONTROL", "Force Device Coherency", recs[7]) == 0, "xml PC Xe2 DW1[5] cleared")

    verify_header("gen80", "STATE_BASE_ADDRESS", recs[8])
    verify_header("gen90", "STATE_BASE_ADDRESS", recs[9])
    verify_header("gen125", "STATE_BASE_ADDRESS", recs[10])
    check(get_field("gen125", "instruction", "STATE_BASE_ADDRESS", "General State MOCS", recs[10]) == (3 << 1), "xml SBA MOCS")
    check(get_field("gen125", "instruction", "STATE_BASE_ADDRESS", "Stateless Data Port Access MOCS", recs[10]) == (3 << 1), "xml SBA Stateless MOCS")

    verify_header("gen125", "COMPUTE_WALKER", recs[11])
    check(get_field("gen125", "struct", "COMPUTE_WALKER_BODY", "SIMD Size", recs[11], 1) == 0, "xml CW125 SIMD")
    check(get_field("gen125", "struct", "COMPUTE_WALKER_BODY", "Message SIMD", recs[11], 1) == 0, "xml CW125 MsgSIMD")
    check(get_field("gen125", "struct", "COMPUTE_WALKER_BODY", "Emit Inline Parameter", recs[11], 1) == 1, "xml CW125 Inline")
    check(get_field("gen125", "struct", "INTERFACE_DESCRIPTOR_DATA", "Shared Local Memory Size", recs[11], 18) == 3, "xml CW125 SLM")
    check(get_field("gen125", "struct", "INTERFACE_DESCRIPTOR_DATA", "Barrier Enable", recs[11], 18) == 1, "xml CW125 Barrier")

    verify_header("xe2", "COMPUTE_WALKER", recs[12])
    check(get_field("xe2", "struct", "COMPUTE_WALKER_BODY", "SIMD Size", recs[12], 1) == 1, "xml CWXe2 SIMT16")
    check(get_field("xe2", "struct", "COMPUTE_WALKER_BODY", "Message SIMD", recs[12], 1) == 1, "xml CWXe2 MsgSIMT16")
    check(get_field("xe2", "struct", "INTERFACE_DESCRIPTOR_DATA", "Shared Local Memory Size", recs[12], 19) == 10, "xml CWXe2 SLM 96K")
    check(get_field("xe2", "struct", "INTERFACE_DESCRIPTOR_DATA", "Number Of Barriers", recs[12], 19) == 1, "xml CWXe2 Barriers")

    verify_header("xe3", "COMPUTE_WALKER", recs[13])
    check(get_field("xe3", "struct", "INTERFACE_DESCRIPTOR_DATA", "Registers Per Thread", recs[13], 19) == 7, "xml CWXe3 RPT")

    verify_header("gen90", "MEDIA_VFE_STATE", recs[14])
    verify_header("gen120", "MEDIA_VFE_STATE", recs[14])
    verify_header("gen90", "MEDIA_CURBE_LOAD", recs[15])
    verify_header("gen90", "MEDIA_INTERFACE_DESCRIPTOR_LOAD", recs[16])
    verify_header("gen90", "MEDIA_STATE_FLUSH", recs[17])
    verify_header("gen90", "GPGPU_WALKER", recs[18])
    verify_header("gen120", "GPGPU_WALKER", recs[18])
    check(get_field("gen90", "instruction", "GPGPU_WALKER", "SIMD Size", recs[18]) == 1, "xml GPGPU SIMD16")
    check(get_field("gen90", "instruction", "GPGPU_WALKER", "Thread Width Counter Maximum", recs[18]) == 7, "xml GPGPU threads")
    check(get_field("gen90", "instruction", "GPGPU_WALKER", "Thread Group ID X Dimension", recs[18]) == 32, "xml GPGPU grid_x")

    verify_header("gen125", "STATE_COMPUTE_MODE", recs[19])
    verify_header("xe2", "STATE_COMPUTE_MODE", recs[20])
    verify_header("xe3", "STATE_COMPUTE_MODE", recs[21])
    check(get_field("xe3", "instruction", "STATE_COMPUTE_MODE", "Enable Variable Register Size Allocation", recs[21]) == 1, "xml SCM Xe3 VRT")
    check(get_field("xe3", "instruction", "STATE_COMPUTE_MODE", "Enable Variable Register Size Allocation Mask", recs[21]) == 1, "xml SCM Xe3 VRT mask")

    verify_header("gen80", "3DSTATE_DEPTH_BUFFER", recs[27])
    check(get_field("gen80", "instruction", "3DSTATE_DEPTH_BUFFER", "Surface Format", recs[27]) == 1, "xml DEPTH Gen8 fmt")
    check(get_field("gen80", "instruction", "3DSTATE_DEPTH_BUFFER", "Width", recs[27]) == 639, "xml DEPTH Gen8 w")
    check(get_field("gen80", "instruction", "3DSTATE_DEPTH_BUFFER", "Height", recs[27]) == 479, "xml DEPTH Gen8 h")
    verify_header("gen120", "3DSTATE_DEPTH_BUFFER", recs[28])
    check(get_field("gen120", "instruction", "3DSTATE_DEPTH_BUFFER", "Surface Format", recs[28]) == 1, "xml DEPTH Gen12 fmt")
    check(get_field("gen120", "instruction", "3DSTATE_DEPTH_BUFFER", "Width", recs[28]) == 639, "xml DEPTH Gen12 w")
    verify_header("gen125", "3DSTATE_DEPTH_BUFFER", recs[29])
    check(get_field("gen125", "instruction", "3DSTATE_DEPTH_BUFFER", "Tiled Mode", recs[29]) == 3, "xml DEPTH Gen12.5 TILE4")
    verify_header("xe2", "3DSTATE_DEPTH_BUFFER", recs[30])
    check(get_field("xe2", "instruction", "3DSTATE_DEPTH_BUFFER", "Tiled Mode", recs[30]) == 3, "xml DEPTH Xe2 TILE4")

    check(get_field("gen125", "struct", "RENDER_SURFACE_STATE", "Surface Vertical Alignment", recs[31]) == 1, "xml RT VALIGN_4")
    check(get_field("gen125", "struct", "RENDER_SURFACE_STATE", "Shader Channel Select Red", recs[31]) == 4, "xml RT SCS R")
    check(get_field("gen125", "struct", "RENDER_SURFACE_STATE", "Shader Channel Select Alpha", recs[31]) == 7, "xml RT SCS A")

    verify_header("gen125", "3DSTATE_PS", recs[32], base_dw=16)
    verify_header("gen125", "3DSTATE_PS_EXTRA", recs[32], base_dw=28)
    check(get_field("gen125", "instruction", "3DSTATE_PS", "8 Pixel Dispatch Enable", recs[32], 16) == 1, "xml PS Gen12.5 8px")
    check(get_field("gen125", "instruction", "3DSTATE_PS_EXTRA", "Pixel Shader Valid", recs[32], 28) == 1, "xml PS_EXTRA Gen12.5 valid")

    verify_header("xe2", "3DSTATE_PS", recs[33], base_dw=16)
    verify_header("xe2", "3DSTATE_PS_EXTRA", recs[33], base_dw=28)
    check(get_field("xe2", "instruction", "3DSTATE_PS", "Kernel 0 Enable", recs[33], 16) == 1, "xml PS Xe2 K0 enable")
    check(get_field("xe2", "instruction", "3DSTATE_PS", "Kernel[0] : SIMD Width", recs[33], 16) == 0, "xml PS Xe2 SIMD16")
    check(get_field("xe2", "instruction", "3DSTATE_PS_EXTRA", "Pixel Shader Valid", recs[33], 28) == 1, "xml PS_EXTRA Xe2 valid")

    # Carbon #6, #13, #14, #16 GenXML oracle regressions
    verify_header("xe2", "COMPUTE_WALKER", recs[37])
    check(get_field("xe2", "struct", "COMPUTE_WALKER_BODY", "Execution Mask", recs[37], 1) == 0xff, "xml CWXe2 partial (8,1,1) exec mask")
    check(get_field("xe2", "struct", "INTERFACE_DESCRIPTOR_DATA", "Number of Threads in GPGPU Thread Group", recs[37], 19) == 1, "xml CWXe2 promoted threads=1")

    verify_header("gen125", "COMPUTE_WALKER", recs[38])
    check(get_field("gen125", "struct", "COMPUTE_WALKER_BODY", "Execution Mask", recs[38], 1) == 0x1f, "xml CW125 partial (5,1,1) exec mask")

    verify_header("xe3", "COMPUTE_WALKER", recs[39])
    check(get_field("xe3", "struct", "INTERFACE_DESCRIPTOR_DATA", "Registers Per Thread", recs[39], 19) == 3, "xml CWXe3 reg_count=116 round-up RPT=3")
    check(get_field("xe3", "struct", "INTERFACE_DESCRIPTOR_DATA", "Registers Per Thread", recs[40], 0) == 3, "xml IDD Xe3 reg_count=116 round-up RPT=3")

    verify_header("gen125", "3DSTATE_DEPTH_BUFFER", recs[41], base_dw=1)
    check(get_field("gen125", "instruction", "3DSTATE_DEPTH_BUFFER", "Surface Pitch", recs[41], 1) == 511, "xml RP Gen12.5 128B Tile4 depth pitch")
    verify_header("xe2", "3DSTATE_DEPTH_BUFFER", recs[42][:8])
    check(get_field("xe2", "instruction", "3DSTATE_DEPTH_BUFFER", "Surface Pitch", recs[42], 0) == 511, "xml RP Xe2 128B Tile4 depth pitch")
    check(get_field("xe2", "instruction", "3DSTATE_PS", "Kernel 0 Enable", recs[42], 24) == 1, "xml RP Xe2 PS K0 enable")
    verify_header("xe3", "3DSTATE_DEPTH_BUFFER", recs[43][:8])
    check(get_field("xe3", "instruction", "3DSTATE_DEPTH_BUFFER", "Surface Pitch", recs[43], 0) == 511, "xml RP Xe3 128B Tile4 depth pitch")
    verify_header("xe3", "3DSTATE_VS", recs[43], base_dw=8)
    verify_header("xe3", "3DSTATE_PS", recs[43], base_dw=24)
    check(get_field("xe3", "instruction", "3DSTATE_VS", "Registers Per Thread", recs[43], 8) == 3, "xml RP Xe3 VS DW3 RPT=3")
    check(get_field("xe3", "instruction", "3DSTATE_PS", "Registers Per Thread", recs[43], 24) == 3, "xml RP Xe3 PS DW3 RPT=3")
    print(f"PASS: Mesa GenXML XML-driven oracle verified {checks} assertions across gen80..xe3!")
else:
    print(f"PASS: Embedded GenXML oracle verified {checks} assertions (Mesa GenXML tree not present)")
PY

echo "ALL INTEL GEN8..XE3 COMMAND-STREAMER, COMPUTE & 3D GENXML TESTS PASSED"
