// std/gpu/intel/cmd.asm — Layer 1: Freestanding Intel Gen12/Xe MI Batch-Buffer Builder
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/intel/mi_regs.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.
// All packet emitters check capacity atomically before writing (never emit partial packets).

module_version 1, 0, 0

import "../types.asm" as gt
import "mi_regs.asm" as mi

// Caller-owned MI batch-buffer stream state (24 bytes)
struct BatchStream
	base:   u64 // +0  pointer to caller u32[] command buffer
	dwords: u64 // +8  dwords written so far
	cap:    u64 // +16 capacity in dwords
end
assert BatchStream.SIZE == 24
assert BatchStream.dwords == 8
assert BatchStream.cap == 16

// Descriptor for 39-dword Gen12/Xe COMPUTE_WALKER packet (64 bytes)
struct ComputeWalkerDesc
	kernel_offset:     u64 // +0  instruction offset from Instruction Base Address
	indirect_data_va:  u64 // +8  indirect payload GPU VA (or offset)
	indirect_data_len: u32 // +16 indirect payload bytes (64B aligned)
	binding_table_off: u32 // +20 binding table offset from Surface State Base
	local_x:           u32 // +24 workgroup local size X
	local_y:           u32 // +28 workgroup local size Y
	local_z:           u32 // +32 workgroup local size Z
	grid_x:            u32 // +36 workgroup grid dimension X
	grid_y:            u32 // +40 workgroup grid dimension Y
	grid_z:            u32 // +44 workgroup grid dimension Z
	simd_size:         u32 // +48 mi.WALKER_SIMD8 / SIMD16 / SIMD32
	slm_bytes:         u32 // +52 shared local memory size in bytes
	threads_per_tg:    u32 // +56 thread count per threadgroup (1..64)
	flags:             u32 // +60 optional walker flags
end
assert ComputeWalkerDesc.SIZE == 64
assert ComputeWalkerDesc.grid_x == 36
assert ComputeWalkerDesc.simd_size == 48

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function init(stream: *BatchStream, buf: *u32, cap_dwords: u64): i64
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function len_bytes(stream: *const BatchStream): u64
contract len_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_dword(stream: *BatchStream, word: u32): i64
contract emit_dword
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_noop(stream: *BatchStream, count: u64): i64
contract emit_noop
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_bb_end(stream: *BatchStream): i64
contract emit_bb_end
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_bb_start(stream: *BatchStream, target_va: u64, flags: u32): i64
contract emit_bb_start
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_store_data_imm(stream: *BatchStream, dst_va: u64, val_lo: u32, val_hi: u32, is_64bit: u32): i64
contract emit_store_data_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_semaphore_wait(stream: *BatchStream, addr_va: u64, value: u32, compare_op: u32): i64
contract emit_semaphore_wait
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_pipe_control(stream: *BatchStream, flags: u32, post_sync_va: u64, imm_lo: u32, imm_hi: u32): i64
contract emit_pipe_control
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_state_base_address(stream: *BatchStream, general_va: u64, surface_va: u64, dynamic_va: u64, instruction_va: u64, indirect_va: u64): i64
contract emit_state_base_address
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_compute_walker(stream: *BatchStream, desc: *const ComputeWalkerDesc): i64
contract emit_compute_walker
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit cmd.text`)
// ============================================================================

region text, align=16

init:
	do
		let st @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
		let t0 @ abi.t0, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if buf == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if cap == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		mem64[st + BatchStream.base] = buf
		t0 = 0
		mem64[st + BatchStream.dwords] = t0
		mem64[st + BatchStream.cap] = cap
		res = gt.GPU_OK
		ret
	end

len_bytes:
	do
		let st @ abi.arg0, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		res = mem64[st + BatchStream.dwords]
		res = res << 2
		ret
	end

emit_dword:
	do
		let st @ abi.arg0, val @ abi.arg1
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		if cur >=u cap then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		cap = mem64[st + BatchStream.base]
		mem32[cap + cur * 4] = val
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_noop:
	do
		let st @ abi.arg0, count @ abi.arg1, base @ abi.arg2
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if count >u base then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		cap = mi.MI_NOOP_HDR
		while count >u 0 do
			mem32[base + cur * 4] = cap
			cur = cur + 1
			count = count - 1
		end
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_bb_end:
	do
		let st @ abi.arg0, hdr @ abi.arg1
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		if cur >=u cap then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		cap = mem64[st + BatchStream.base]
		movi @hdr, mi.MI_BB_END_HDR
		mem32[cap + cur * 4] = hdr
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_bb_start:
	do
		let st @ abi.arg0, va @ abi.arg1, flg @ abi.arg2, base @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 3 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		movi @cap, mi.MI_BB_START_HDR
		flg = flg & 0xff00
		cap = cap | flg
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = va
		cur = cur + 1
		cap := va
		cap = cap >> 32
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_store_data_imm:
	do
		let st @ abi.arg0, va @ abi.arg1, vlo @ abi.arg2, vhi @ abi.arg3, is64 @ abi.arg4, base @ abi.arg5
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if is64 ~= 0 then
			if base <u 5 then
				res = gt.GPU_ERR_OVERFLOW
				ret
			end
			base = mem64[st + BatchStream.base]
			movi @cap, mi.MI_STORE_DATA_IMM_HDR64
			mem32[base + cur * 4] = cap
			cur = cur + 1
			mem32[base + cur * 4] = va
			cur = cur + 1
			cap := va
			cap = cap >> 32
			mem32[base + cur * 4] = cap
			cur = cur + 1
			mem32[base + cur * 4] = vlo
			cur = cur + 1
			mem32[base + cur * 4] = vhi
			cur = cur + 1
		else
			if base <u 4 then
				res = gt.GPU_ERR_OVERFLOW
				ret
			end
			base = mem64[st + BatchStream.base]
			movi @cap, mi.MI_STORE_DATA_IMM_HDR32
			mem32[base + cur * 4] = cap
			cur = cur + 1
			mem32[base + cur * 4] = va
			cur = cur + 1
			cap := va
			cap = cap >> 32
			mem32[base + cur * 4] = cap
			cur = cur + 1
			mem32[base + cur * 4] = vlo
			cur = cur + 1
		end
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_semaphore_wait:
	do
		let st @ abi.arg0, va @ abi.arg1, val @ abi.arg2, cmp_op @ abi.arg3, base @ abi.arg4
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 5 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		movi @cap, mi.MI_SEMAPHORE_WAIT_HDR
		cmp_op = cmp_op & 7
		cmp_op = cmp_op << 12
		cap = cap | cmp_op
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = val
		cur = cur + 1
		mem32[base + cur * 4] = va
		cur = cur + 1
		cap := va
		cap = cap >> 32
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_pipe_control:
	do
		let st @ abi.arg0, flg @ abi.arg1, va @ abi.arg2, ilo @ abi.arg3, ihi @ abi.arg4, base @ abi.arg5
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 6 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		cap := flg
		cap = cap & mi.PC_DC_FLUSH_ENABLE
		if cap ~= 0 then
			movi @cap, mi.CMD_PIPE_CONTROL_HDR | mi.PC_DW0_HDC_FLUSH
		else
			movi @cap, mi.CMD_PIPE_CONTROL_HDR
		end
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = flg
		cur = cur + 1
		mem32[base + cur * 4] = va
		cur = cur + 1
		cap := va
		cap = cap >> 32
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = ilo
		cur = cur + 1
		mem32[base + cur * 4] = ihi
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_state_base_address:
	do
		let st @ abi.arg0, gen_va @ abi.arg1, surf_va @ abi.arg2
		let dyn_va @ abi.arg3, inst_va @ abi.arg4, ind_va @ abi.arg5
		let base @ abi.s0, cur @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, align 16
			if st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cur = mem64[st + BatchStream.dwords]
			t0 = mem64[st + BatchStream.cap]
			t1 := t0
			t1 = t1 - cur
			if t1 <u 22 then
				res = gt.GPU_ERR_OVERFLOW
				goto .done
			end
			base = mem64[st + BatchStream.base]
			// DW0: STATE_BASE_ADDRESS header (22 dwords)
			movi @t0, mi.CMD_STATE_BASE_ADDRESS_HDR
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW1..DW2: General State Base Address + Modify Enable
			t0 := gen_va
			t0 = t0 | mi.SBA_MODIFY_ENABLE
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t0 := gen_va
			t0 = t0 >> 32
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW3: Stateless Data Port Access MOCS (0)
			t0 = 0
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW4..DW5: Surface State Base Address + Modify Enable
			t0 := surf_va
			t0 = t0 | mi.SBA_MODIFY_ENABLE
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t0 := surf_va
			t0 = t0 >> 32
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW6..DW7: Dynamic State Base Address + Modify Enable
			t0 := dyn_va
			t0 = t0 | mi.SBA_MODIFY_ENABLE
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t0 := dyn_va
			t0 = t0 >> 32
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW8..DW9: Indirect Object Base Address + Modify Enable
			t0 := ind_va
			t0 = t0 | mi.SBA_MODIFY_ENABLE
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t0 := ind_va
			t0 = t0 >> 32
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW10..DW11: Instruction Base Address + Modify Enable
			t0 := inst_va
			t0 = t0 | mi.SBA_MODIFY_ENABLE
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t0 := inst_va
			t0 = t0 >> 32
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW12..DW15: Buffer Sizes (all max 0xfffff001 with Modify Enable)
			movi @t0, 0xfffff001
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1
			// DW16..DW21: Bindless Surface/Sampler Base & Size (zeroed)
			t0 = 0
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1
			mem32[base + cur * 4] = t0
			cur = cur + 1

			mem64[st + BatchStream.dwords] = cur
			res = gt.GPU_OK
			.done:
		end
		ret
	end

emit_compute_walker:
	do
		let st @ abi.arg0, desc @ abi.arg1, base @ abi.arg2, idx @ abi.arg3, val @ abi.arg4
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if desc == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 39 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]

		// Zero all 39 dwords first, then populate active fields
		idx = 0
		val = 0
		while idx <u 39 do
			cap := cur
			cap = cap + idx
			mem32[base + cap * 4] = val
			idx = idx + 1
		end

		// DW0: COMPUTE_WALKER header (39 dwords, 0x72080025)
		movi @val, mi.CMD_COMPUTE_WALKER_HDR
		mem32[base + cur * 4] = val
		// DW2: Indirect Data Length [16:0]
		val = mem32[desc + ComputeWalkerDesc.indirect_data_len]
		movi @idx, 0x1ffff
		val = val & idx
		cap := cur
		cap = cap + 2
		mem32[base + cap * 4] = val
		// DW3: Indirect Data Start Address [31:6]
		val = mem32[desc + ComputeWalkerDesc.indirect_data_va]
		val = val & -64
		cap := cur
		cap = cap + 3
		mem32[base + cap * 4] = val
		// DW4: SimdSize[31:30] | GenerateLocalId[29] | EmitLocal[28:26]
		val = mem32[desc + ComputeWalkerDesc.simd_size]
		movi @idx, mi.WALKER_GENERATE_LOCAL_ID | mi.WALKER_EMIT_LOCAL_XYZ
		val = val | idx
		cap := cur
		cap = cap + 4
		mem32[base + cap * 4] = val
		// DW5: ExecutionMask = 0xffffffff
		movi @val, 0xffffffff
		cap := cur
		cap = cap + 5
		mem32[base + cap * 4] = val
		// DW6: ((local_x-1)&0x3ff) | (((local_y-1)&0x3ff)<<10) | (((local_z-1)&0x3ff)<<20)
		val = mem32[desc + ComputeWalkerDesc.local_x]
		if val == 0 then
			val = 1
		end
		val = val - 1
		val = val & 0x3ff
		idx = mem32[desc + ComputeWalkerDesc.local_y]
		if idx == 0 then
			idx = 1
		end
		idx = idx - 1
		idx = idx & 0x3ff
		idx = idx << 10
		val = val | idx
		idx = mem32[desc + ComputeWalkerDesc.local_z]
		if idx == 0 then
			idx = 1
		end
		idx = idx - 1
		idx = idx & 0x3ff
		idx = idx << 20
		val = val | idx
		cap := cur
		cap = cap + 6
		mem32[base + cap * 4] = val
		// DW7..DW9: Thread Group ID X/Y/Z dimensions (grid_x, grid_y, grid_z)
		val = mem32[desc + ComputeWalkerDesc.grid_x]
		cap := cur
		cap = cap + 7
		mem32[base + cap * 4] = val
		val = mem32[desc + ComputeWalkerDesc.grid_y]
		cap := cur
		cap = cap + 8
		mem32[base + cap * 4] = val
		val = mem32[desc + ComputeWalkerDesc.grid_z]
		cap := cur
		cap = cap + 9
		mem32[base + cap * 4] = val
		// DW18..DW25: Embedded Interface Descriptor Data
		// DW18: Kernel Start Pointer [31:6] (DW19 = 0 MBZ)
		val = mem32[desc + ComputeWalkerDesc.kernel_offset]
		val = val & -64
		cap := cur
		cap = cap + 18
		mem32[base + cap * 4] = val
		// DW22: Binding Table Pointer [31:5]
		val = mem32[desc + ComputeWalkerDesc.binding_table_off]
		val = val & -32
		cap := cur
		cap = cap + 22
		mem32[base + cap * 4] = val
		// DW23 (IDD DW5): Threads per TG [9:0] | SLM size in 4KB units [20:16]
		val = mem32[desc + ComputeWalkerDesc.threads_per_tg]
		val = val & 0x3ff
		idx = mem32[desc + ComputeWalkerDesc.slm_bytes]
		idx = idx + 4095
		idx = idx >> 12
		idx = idx & 0x1f
		idx = idx << 16
		val = val | idx
		cap := cur
		cap = cap + 23
		mem32[base + cap * 4] = val

		cur = cur + 39
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

end
