// std/gpu/intel/compute.asm — Layer 1: Freestanding Intel Gen12/Xe Compute Dispatch & State Builder
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/intel/mi_regs.asm), Layer 1 (std/gpu/intel/cmd.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.

module_version 1, 0, 0

import "../types.asm" as gt
import "mi_regs.asm" as mi
import "cmd.asm" as icmd

SURFACE_STATE_STRIDE = 64
BINDING_TABLE_ALIGN  = 32

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function write_surface_state(out_state: *u8, gpu_va: u64, size_bytes: u32, mocs: u32): i64
contract write_surface_state
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_binding_table(out_table: *u32, base_surface_off: u32, count: u32): i64
contract write_binding_table
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_interface_descriptor(out_desc: *u8, kernel_off: u64, binding_table_off: u32, threads_per_tg: u32, slm_bytes: u32): i64
contract write_interface_descriptor
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_pipeline_select(stream: *u8): i64
contract emit_pipeline_select
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_cfe_state(stream: *u8, max_threads: u32, scratch_bytes: u32): i64
contract emit_cfe_state
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_dispatch(stream: *u8, desc: *const u8, emit_flush: u32): i64
contract emit_dispatch
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit compute.text`)
// ============================================================================

region text, align=16

// Builds a 64-byte Gen12/Xe RENDER_SURFACE_STATE for a RAW storage buffer.
write_surface_state:
	do
		let out @ abi.arg0, va @ abi.arg1, sz @ abi.arg2, mocs @ abi.arg3, idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if out == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @t0, 0xffffffff
		sz = sz & t0
		if sz == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		// Zero all 16 dwords
		idx = 0
		t0 = 0
		while idx <u 16 do
			mem32[out + idx * 4] = t0
			idx = idx + 1
		end

		// DW0: SURFTYPE_BUFFER | SURF_FMT_RAW
		movi @t0, mi.SURF_TYPE_BUFFER | mi.SURF_FMT_RAW
		mem32[out + mi.RenderSurfaceState.dw0] = t0

		// DW1: MOCS in bits [30:25]
		t0 := mocs
		t0 = t0 & 0x3f
		t0 = t0 << 25
		mem32[out + mi.RenderSurfaceState.dw1] = t0

		// Size-1 split across Gen12/Xe buffer dimensions:
		//   DW2[13:0]  = width  = (sz - 1) & 0x7f
		//   DW2[29:16] = height = ((sz - 1) >> 7) & 0x3fff
		//   DW3[31:21] = depth  = ((sz - 1) >> 21) & 0x7ff
		t1 := sz
		t1 = t1 - 1
		t0 := t1
		t0 = t0 & 0x7f
		idx := t1
		idx = idx >> 7
		idx = idx & 0x3fff
		idx = idx << 16
		t0 = t0 | idx
		mem32[out + mi.RenderSurfaceState.dw2] = t0

		t0 := t1
		t0 = t0 >> 21
		t0 = t0 & 0x7ff
		t0 = t0 << 21
		mem32[out + mi.RenderSurfaceState.dw3] = t0

		// DW8..DW9: 64-bit Surface Base Address
		mem32[out + mi.RenderSurfaceState.dw8] = va
		t0 := va
		t0 = t0 >> 32
		mem32[out + mi.RenderSurfaceState.dw9] = t0

		res = gt.GPU_OK
		ret
	end

// Writes `count` binding table entries (each 32-bit surface state offset, 64B aligned & stride).
write_binding_table:
	do
		let out @ abi.arg0, base_off @ abi.arg1, cnt @ abi.arg2, idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if out == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @t0, 0xffffffff
		base_off = base_off & t0
		cnt = cnt & t0
		t1 := base_off
		t1 = t1 & 63
		if t1 ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		idx = 0
		t0 := base_off
		while idx <u cnt do
			mem32[out + idx * 4] = t0
			t0 = t0 + SURFACE_STATE_STRIDE
			idx = idx + 1
		end
		res = gt.GPU_OK
		ret
	end

// Builds a 32-byte Gen12/Xe INTERFACE_DESCRIPTOR_DATA record.
write_interface_descriptor:
	do
		let out @ abi.arg0, kern_off @ abi.arg1, bt_off @ abi.arg2
		let threads @ abi.arg3, slm @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if out == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @t0, 0xffffffff
		bt_off = bt_off & t0
		threads = threads & t0
		slm = slm & t0
		t1 := kern_off
		t1 = t1 & 63
		if t1 ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		t1 := bt_off
		t1 = t1 & 31
		if t1 ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		// DW0: 32-bit 64B-aligned KernelStartPointer[31:6]; DW1: MBZ (0)
		t0 := kern_off
		t0 = t0 & -64
		mem32[out + mi.InterfaceDescriptor.kernel_start_lo] = t0
		t0 = 0
		mem32[out + mi.InterfaceDescriptor.kernel_start_hi] = t0
		mem32[out + mi.InterfaceDescriptor.dw2] = t0
		mem32[out + mi.InterfaceDescriptor.sampler_state_ptr] = t0
		mem32[out + mi.InterfaceDescriptor.binding_table_ptr] = bt_off
		// DW5: ThreadsPerThreadGroup[9:0] | SharedLocalMemorySize[20:16] (4KB units)
		t0 := threads
		t0 = t0 & 0x3ff
		t1 := slm
		t1 = t1 + 4095
		t1 = t1 >> 12
		t1 = t1 & 0x1f
		t1 = t1 << 16
		t0 = t0 | t1
		mem32[out + mi.InterfaceDescriptor.dw5] = t0
		// DW6..DW7: 0
		t0 = 0
		mem32[out + mi.InterfaceDescriptor.dw6] = t0
		mem32[out + mi.InterfaceDescriptor.dw7] = t0
		res = gt.GPU_OK
		ret
	end

// Emits 1-dword PIPELINE_SELECT (GPGPU/Compute).
emit_pipeline_select:
	do
		let st @ abi.arg0, val @ abi.arg1
		movi @val, mi.CMD_PIPELINE_SELECT_GPGPU
		tail_invoke icmd.emit_dword
	end

// Emits 6-dword Gen12/Xe CFE_STATE packet atomically (DW1[9:0] MBZ masked).
emit_cfe_state:
	do
		let st @ abi.arg0, max_thr @ abi.arg1, scratch @ abi.arg2, base @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @cap, 0xffffffff
		max_thr = max_thr & cap
		scratch = scratch & cap
		cur = mem64[st + icmd.BatchStream.dwords]
		cap = mem64[st + icmd.BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 6 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + icmd.BatchStream.base]
		movi @cap, mi.CMD_CFE_STATE_HDR
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW1: ScratchSpaceBuffer[31:10] (bits [9:0] MBZ)
		cap := scratch
		cap = cap & -1024
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW3: Maximum Number of Threads in bits [31:16]
		cap := max_thr
		cap = cap & 0xffff
		cap = cap << 16
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem64[st + icmd.BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits PIPELINE_SELECT(GPGPU) + CFE_STATE + COMPUTE_WALKER + optional post-dispatch PIPE_CONTROL.
// Atomic: restores BatchStream.dwords on any error/overflow.
emit_dispatch:
	do
		let p_st @ abi.arg0, p_desc @ abi.arg1, p_flush @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let st @ abi.s0, desc @ abi.s1, flg @ abi.s2, saved_dw @ abi.s3
		let res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			if p_st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_desc == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			st := p_st
			desc := p_desc
			flg := p_flush
			saved_dw = mem64[st + icmd.BatchStream.dwords]

			invoke emit_pipeline_select
			if res ~= 0 then
				goto .rollback
			end

			p_st := st
			p_desc = 64
			p_flush = 0
			invoke emit_cfe_state
			if res ~= 0 then
				goto .rollback
			end

			p_st := st
			p_desc := desc
			invoke icmd.emit_compute_walker
			if res ~= 0 then
				goto .rollback
			end

			if flg ~= 0 then
				p_st := st
				movi @p_desc, mi.PC_COMPUTE_FLUSH_FLAGS
				p_flush = 0
				a3 = 0
				a4 = 0
				invoke icmd.emit_pipe_control
				if res ~= 0 then
					goto .rollback
				end
			end

			res = gt.GPU_OK
			goto .done

			.rollback:
			mem64[st + icmd.BatchStream.dwords] = saved_dw
			.done:
		end
		ret
	end

end
