// std/gpu/intel/cmd.asm — Layer 1: Freestanding Intel Gen8..Xe3 MI Batch-Buffer Builder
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

// Descriptor for Gen8..Xe3 STATE_BASE_ADDRESS (40 bytes)
struct StateBaseAddressDesc
	general_va:     u64 // +0  General State Base Address (4KB aligned)
	surface_va:     u64 // +8  Surface State Base Address (4KB aligned)
	dynamic_va:     u64 // +16 Dynamic State Base Address (4KB aligned)
	instruction_va: u64 // +24 Instruction Base Address (4KB aligned)
	indirect_va:    u64 // +32 Indirect Object Base Address (4KB aligned)
end
assert StateBaseAddressDesc.SIZE == 40

// Descriptor for Gen12.5/Xe2/Xe3 COMPUTE_WALKER packet (80 bytes; offsets 0..63 ABI-stable)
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
	arg_va:            u64 // +64 64-bit inline argument block GPU VA (sets Emit Inline Parameter)
	uses_barrier:      u32 // +72 non-zero if shader uses workgroup barriers
	reg_count:         u32 // +76 GRF count per thread for Xe3 VRT (0 -> default 128)
end
assert ComputeWalkerDesc.SIZE == 80
assert ComputeWalkerDesc.grid_x == 36
assert ComputeWalkerDesc.simd_size == 48
assert ComputeWalkerDesc.arg_va == 64

// Descriptor for Gen8/Gen9/Gen12.0 15-dword GPGPU_WALKER packet (48 bytes)
struct GpgpuWalkerDesc
	indirect_va:    u64 // +0  indirect payload offset from Indirect Object Base (64B aligned)
	idd_offset:     u32 // +8  interface descriptor index (bits [5:0])
	indirect_len:   u32 // +12 indirect payload length in bytes (bits [16:0])
	simd_size:      u32 // +16 mi.WALKER_SIMD8 / SIMD16 / SIMD32 (bits [31:30])
	grid_x:         u32 // +20 workgroup grid dimension X
	grid_y:         u32 // +24 workgroup grid dimension Y
	grid_z:         u32 // +28 workgroup grid dimension Z
	threads_per_tg: u32 // +32 thread count per threadgroup (1..64)
	right_mask:     u32 // +36 right execution mask (0 -> 0xffffffff)
	bottom_mask:    u32 // +40 bottom execution mask (0 -> 0xffffffff)
	_pad0:          u32 // +44
end
assert GpgpuWalkerDesc.SIZE == 48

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
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_store_data_imm(stream: *BatchStream, dst_va: u64, val_lo: u32, val_hi: u32, is_64bit: u32): i64
contract emit_store_data_imm
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_semaphore_wait_gen(stream: *BatchStream, addr_va: u64, value: u32, compare_op: u32, gen: u32): i64
contract emit_semaphore_wait_gen
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_semaphore_wait(stream: *BatchStream, addr_va: u64, value: u32, compare_op: u32): i64
contract emit_semaphore_wait
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_pipe_control_gen(stream: *BatchStream, flags: u32, post_sync_va: u64, imm_lo: u32, imm_hi: u32, gen: u32): i64
contract emit_pipe_control_gen
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_pipe_control(stream: *BatchStream, flags: u32, post_sync_va: u64, imm_lo: u32, imm_hi: u32): i64
contract emit_pipe_control
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_state_base_address_gen(stream: *BatchStream, desc: *const StateBaseAddressDesc, gen: u32, mocs: u32): i64
contract emit_state_base_address_gen
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function emit_state_base_address(stream: *BatchStream, general_va: u64, surface_va: u64, dynamic_va: u64, instruction_va: u64, indirect_va: u64): i64
contract emit_state_base_address
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function emit_compute_walker_gen(stream: *BatchStream, desc: *const ComputeWalkerDesc, gen: u32): i64
contract emit_compute_walker_gen
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function emit_compute_walker(stream: *BatchStream, desc: *const ComputeWalkerDesc): i64
contract emit_compute_walker
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function emit_media_vfe_state(stream: *BatchStream, max_threads: u32, urb_entries: u32, curbe_alloc_size: u32, scratch_va: u64): i64
contract emit_media_vfe_state
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_media_curbe_load(stream: *BatchStream, curbe_len: u32, curbe_start_off: u32): i64
contract emit_media_curbe_load
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_media_id_load(stream: *BatchStream, id_len: u32, id_start_off: u32): i64
contract emit_media_id_load
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_media_state_flush(stream: *BatchStream): i64
contract emit_media_state_flush
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_gpgpu_walker(stream: *BatchStream, desc: *const GpgpuWalkerDesc): i64
contract emit_gpgpu_walker
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_state_compute_mode(stream: *BatchStream, gen: u32): i64
contract emit_state_compute_mode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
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
		movi @cap, 0x0040ff00
		flg = flg & cap
		movi @cap, mi.MI_BB_START_HDR
		cap = cap | flg
		mem32[base + cur * 4] = cap
		cur = cur + 1
		va = va & -4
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
		va = va & -4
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

// Emits Gen-aware MI_SEMAPHORE_WAIT: 4 dwords on Gen8..Gen12.5, 5 dwords on Xe2/Xe3.
emit_semaphore_wait_gen:
	do
		let st @ abi.arg0, va @ abi.arg1, val @ abi.arg2, cmp_op @ abi.arg3, gen @ abi.arg4, base @ abi.arg5
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @cap, 0xffffffff
		gen = gen & cap
		va = va & -4
		cmp_op = cmp_op & 7
		cmp_op = cmp_op << 12
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if gen >=u mi.IntelGen.XE2 then
			if base <u 5 then
				res = gt.GPU_ERR_OVERFLOW
				ret
			end
			base = mem64[st + BatchStream.base]
			movi @cap, mi.MI_SEMAPHORE_WAIT_HDR_XE2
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
		else
			if base <u 4 then
				res = gt.GPU_ERR_OVERFLOW
				ret
			end
			base = mem64[st + BatchStream.base]
			movi @cap, mi.MI_SEMAPHORE_WAIT_HDR_GEN9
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
		end
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

emit_semaphore_wait:
	do
		let gen @ abi.arg4
		gen = mi.IntelGen.XE2
		tail_invoke emit_semaphore_wait_gen
	end

// Emits Gen-aware 6-dword PIPE_CONTROL:
//   gen >= 120: sets DW0[9]  (HDC Pipeline Flush) when PC_DC_FLUSH_ENABLE is requested.
//   gen >= 125: sets DW0[11] (Untyped Data Port Cache Flush) when PC_DC_FLUSH_ENABLE is requested.
//   gen >= 200: clears DW1[5] (changed to Force Device Coherency on Xe2/Xe3).
//   Any cache invalidation bit (0x20000c1c) forces DW1[20] (CS Stall).
emit_pipe_control_gen:
	do
		let st @ abi.arg0, flg @ abi.arg1, va @ abi.arg2, ilo @ abi.arg3, ihi @ abi.arg4, gen @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @t1, 0xffffffff
		flg = flg & t1
		gen = gen & t1
		va = va & -4
		t0 = mem64[st + BatchStream.dwords]
		t1 = mem64[st + BatchStream.cap]
		t1 = t1 - t0
		if t1 <u 6 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		// Build DW0 in t0 using gen before reusing gen register as packet pointer
		movi @t0, mi.CMD_PIPE_CONTROL_HDR
		t1 := flg
		t1 = t1 & mi.PC_DC_FLUSH_ENABLE
		if t1 ~= 0 then
			if gen >=u mi.IntelGen.GEN12 then
				movi @t1, mi.PC_DW0_HDC_FLUSH
				t0 = t0 | t1
			end
			if gen >=u mi.IntelGen.GEN125 then
				movi @t1, mi.PC_DW0_UNTYPED_FLUSH
				t0 = t0 | t1
			end
		end
		if gen >=u mi.IntelGen.XE2 then
			movi @t1, 0xffffffdf
			flg = flg & t1
		end
		movi @t1, 0x20000c1c
		t1 = t1 & flg
		if t1 ~= 0 then
			movi @t1, mi.PC_CS_STALL
			flg = flg | t1
		end
		t1 = mem64[st + BatchStream.dwords]
		gen = mem64[st + BatchStream.base]
		t1 = t1 << 2
		gen = gen + t1
		mem32[gen] = t0
		mem32[gen + 4] = flg
		mem32[gen + 8] = va
		t0 := va
		t0 = t0 >> 32
		mem32[gen + 12] = t0
		mem32[gen + 16] = ilo
		mem32[gen + 20] = ihi
		t1 = t1 >> 2
		t1 = t1 + 6
		mem64[st + BatchStream.dwords] = t1
		res = gt.GPU_OK
		ret
	end

emit_pipe_control:
	do
		let gen @ abi.arg5
		gen = mi.IntelGen.GEN12
		tail_invoke emit_pipe_control_gen
	end

// Emits Gen-aware STATE_BASE_ADDRESS: 16 dw (Gen8), 19 dw (Gen9), 22 dw (Gen11..Xe3).
// Masks all 5 base VAs to 4KB and encodes hardware 7-bit MOCS (index << 1) in DW1/3/4/6/8/10.
emit_state_base_address_gen:
	do
		let st @ abi.arg0, desc @ abi.arg1, gen @ abi.arg2, mocs @ abi.arg3
		let base @ abi.s0, cur @ abi.s1, mocs_lo @ abi.s2, total_dw @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			if st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if desc == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			movi @t0, 0xffffffff
			gen = gen & t0
			mocs = mocs & 0x3f

			if gen <u mi.IntelGen.GEN9 then
				total_dw = 16
				movi @t0, mi.CMD_STATE_BASE_ADDRESS_GEN8
			elseif gen <u mi.IntelGen.GEN11 then
				total_dw = 19
				movi @t0, mi.CMD_STATE_BASE_ADDRESS_GEN9
			else
				total_dw = 22
				movi @t0, mi.CMD_STATE_BASE_ADDRESS_HDR
			end

			cur = mem64[st + BatchStream.dwords]
			t1 = mem64[st + BatchStream.cap]
			t1 = t1 - cur
			if t1 <u total_dw then
				res = gt.GPU_ERR_OVERFLOW
				goto .done
			end
			base = mem64[st + BatchStream.base]
			// DW0: STATE_BASE_ADDRESS header
			mem32[base + cur * 4] = t0
			cur = cur + 1

			mocs_lo := mocs
			mocs_lo = mocs_lo << 5
			mocs_lo = mocs_lo | mi.SBA_MODIFY_ENABLE

			// DW1..DW2: General State Base Address
			t1 = mem64[desc + StateBaseAddressDesc.general_va]
			t0 := t1
			t0 = t0 & -4096
			t0 = t0 | mocs_lo
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t1 = t1 >> 32
			mem32[base + cur * 4] = t1
			cur = cur + 1

			// DW3: Stateless Data Port Access MOCS [22:16]
			t0 := mocs
			t0 = t0 << 17
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW4..DW5: Surface State Base Address
			t1 = mem64[desc + StateBaseAddressDesc.surface_va]
			t0 := t1
			t0 = t0 & -4096
			t0 = t0 | mocs_lo
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t1 = t1 >> 32
			mem32[base + cur * 4] = t1
			cur = cur + 1

			// DW6..DW7: Dynamic State Base Address
			t1 = mem64[desc + StateBaseAddressDesc.dynamic_va]
			t0 := t1
			t0 = t0 & -4096
			t0 = t0 | mocs_lo
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t1 = t1 >> 32
			mem32[base + cur * 4] = t1
			cur = cur + 1

			// DW8..DW9: Indirect Object Base Address
			t1 = mem64[desc + StateBaseAddressDesc.indirect_va]
			t0 := t1
			t0 = t0 & -4096
			t0 = t0 | mocs_lo
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t1 = t1 >> 32
			mem32[base + cur * 4] = t1
			cur = cur + 1

			// DW10..DW11: Instruction Base Address
			t1 = mem64[desc + StateBaseAddressDesc.instruction_va]
			t0 := t1
			t0 = t0 & -4096
			t0 = t0 | mocs_lo
			mem32[base + cur * 4] = t0
			cur = cur + 1
			t1 = t1 >> 32
			mem32[base + cur * 4] = t1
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

			// DW16..DW18 (Gen9+): Bindless Surface State Base & Size (zeroed)
			if total_dw >=u 19 then
				t0 = 0
				mem32[base + cur * 4] = t0
				cur = cur + 1
				mem32[base + cur * 4] = t0
				cur = cur + 1
				mem32[base + cur * 4] = t0
				cur = cur + 1
			end
			// DW19..DW21 (Gen11+): Bindless Sampler State Base & Size (zeroed)
			if total_dw >=u 22 then
				t0 = 0
				mem32[base + cur * 4] = t0
				cur = cur + 1
				mem32[base + cur * 4] = t0
				cur = cur + 1
				mem32[base + cur * 4] = t0
				cur = cur + 1
			end

			mem64[st + BatchStream.dwords] = cur
			res = gt.GPU_OK
			.done:
		end
		ret
	end

emit_state_base_address:
	do
		let st @ abi.arg0, gen_va @ abi.arg1, surf_va @ abi.arg2
		let dyn_va @ abi.arg3, inst_va @ abi.arg4, ind_va @ abi.arg5
		frame save abi.lr, locals(desc: StateBaseAddressDesc), align 16
			mem64[stack + frame.desc + StateBaseAddressDesc.general_va] = gen_va
			mem64[stack + frame.desc + StateBaseAddressDesc.surface_va] = surf_va
			mem64[stack + frame.desc + StateBaseAddressDesc.dynamic_va] = dyn_va
			mem64[stack + frame.desc + StateBaseAddressDesc.instruction_va] = inst_va
			mem64[stack + frame.desc + StateBaseAddressDesc.indirect_va] = ind_va
			addr_stack @gen_va, frame.desc
			surf_va = mi.IntelGen.GEN125
			dyn_va = mi.MOCS_DG2_WB
			invoke emit_state_base_address_gen
		end
		ret
	end

// Emits Gen-aware COMPUTE_WALKER:
//   Gen12.5 (<200): 39 dw (0x72080025), IDD@DW18..25, PostSync@DW26..30, InlineData@DW31..38.
//   Xe2/Xe3 (>=200): 40 dw (0x72080026), SIMT16/32 min, DW18=0 (WalkerID), IDD@DW19..26,
//                    PostSync@DW27..31, InlineData@DW32..39, Xe3 IDD.DW2[30:26] RegistersPerThread.
emit_compute_walker_gen:
	do
		let st @ abi.arg0, desc @ abi.arg1, gen @ abi.arg2
		let base @ abi.s0, cur @ abi.s1, total_dw @ abi.s2, idd_off @ abi.s3, lanes_s @ abi.s4
		let idx @ abi.arg3, val @ abi.arg4, aux @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			if st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if desc == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			movi @t0, 0xffffffff
			gen = gen & t0
			if gen >=u mi.IntelGen.XE2 then
				total_dw = 40
				idd_off = 19
			else
				total_dw = 39
				idd_off = 18
			end

			cur = mem64[st + BatchStream.dwords]
			t0 = mem64[st + BatchStream.cap]
			t0 = t0 - cur
			if t0 <u total_dw then
				res = gt.GPU_ERR_OVERFLOW
				goto .done
			end
			base = mem64[st + BatchStream.base]
			t0 := cur
			t0 = t0 << 2
			base = base + t0

			// Zero all 39 or 40 dwords first
			idx = 0
			val = 0
			while idx <u total_dw do
				mem32[base + idx * 4] = val
				idx = idx + 1
			end

			// DW0: COMPUTE_WALKER header
			if gen >=u mi.IntelGen.XE2 then
				movi @val, mi.CMD_COMPUTE_WALKER_XE2_HDR
			else
				movi @val, mi.CMD_COMPUTE_WALKER_HDR
			end
			mem32[base] = val

			// DW2: Indirect Data Length [16:0]
			val = mem32[desc + ComputeWalkerDesc.indirect_data_len]
			movi @t0, 0x1ffff
			val = val & t0
			mem32[base + 8] = val

			// DW3: Indirect Data Start Address [31:6]
			val = mem32[desc + ComputeWalkerDesc.indirect_data_va]
			val = val & -64
			mem32[base + 12] = val

			// DW4: SIMDSize[31:30] | GenerateLocalID[29] | EmitLocal=XYZ[28:26] | MessageSIMD[18:17]
			// Encode simd_val in aux[1:0] and Xe2+ SIMD8->SIMT16 promotion flag in aux[8].
			val = mem32[desc + ComputeWalkerDesc.simd_size]
			val = val >> 30
			val = val & 3
			aux := val
			if gen >=u mi.IntelGen.XE2 then
				if val == 0 then
					val = 1
					aux = 0x101
				end
			end
			t0 := val
			t0 = t0 << 30
			t1 := val
			t1 = t1 << 17
			t0 = t0 | t1
			movi @t1, mi.WALKER_GENERATE_LOCAL_ID | mi.WALKER_EMIT_LOCAL_XYZ
			t0 = t0 | t1
			t1 = mem64[desc + ComputeWalkerDesc.arg_va]
			if t1 ~= 0 then
				movi @idx, mi.WALKER_EMIT_INLINE
				t0 = t0 | idx
			end
			mem32[base + 16] = t0

			// Compute lanes = max(lx,1) * max(ly,1) * max(lz,1) and DW6 local sizes.
			val = mem32[desc + ComputeWalkerDesc.local_x]
			t0 = mem32[desc + ComputeWalkerDesc.local_y]
			t1 = mem32[desc + ComputeWalkerDesc.local_z]
			idx := val
			idx = idx | t0
			idx = idx | t1
			if val == 0 then
				val = 1
			end
			if t0 == 0 then
				t0 = 1
			end
			if t1 == 0 then
				t1 = 1
			end
			lanes_s := val
			lanes_s = lanes_s * t0
			lanes_s = lanes_s * t1

			// DW6: ((lx-1)&0x3ff) | (((ly-1)&0x3ff)<<10) | (((lz-1)&0x3ff)<<20)
			val = val - 1
			val = val & 0x3ff
			t0 = t0 - 1
			t0 = t0 & 0x3ff
			t0 = t0 << 10
			val = val | t0
			t1 = t1 - 1
			t1 = t1 & 0x3ff
			t1 = t1 << 20
			val = val | t1
			mem32[base + 24] = val

			// DW5: Execution Mask for final thread (exact for partial workgroups & Xe2 SIMT16).
			// If all local_x/y/z were 0 (unspecified), preserve full 0xffffffff mask.
			if idx == 0 then
				movi @val, 0xffffffff
			else
				t1 := aux
				t1 = t1 & 3
				if t1 == 0 then
					t0 = 7
					val = 0xff
				elseif t1 == 1 then
					t0 = 15
					movi @val, 0xffff
				else
					t0 = 31
					movi @val, 0xffffffff
				end
				t1 := lanes_s
				t1 = t1 & t0
				if t1 ~= 0 then
					val = 1
					while t1 >u 0 do
						val = val << 1
						t1 = t1 - 1
					end
					val = val - 1
				end
			end
			mem32[base + 20] = val

			// DW7..DW9: Thread Group ID X/Y/Z Dimensions
			val = mem32[desc + ComputeWalkerDesc.grid_x]
			mem32[base + 28] = val
			val = mem32[desc + ComputeWalkerDesc.grid_y]
			mem32[base + 32] = val
			val = mem32[desc + ComputeWalkerDesc.grid_z]
			mem32[base + 36] = val

			// Embedded INTERFACE_DESCRIPTOR_DATA at DW18 (Gen12.5) or DW19 (Xe2/Xe3)
			// IDD DW0: Kernel Start Pointer [31:6]
			val = mem32[desc + ComputeWalkerDesc.kernel_offset]
			val = val & -64
			mem32[base + idd_off * 4] = val

			// IDD DW2 (Xe3+): Registers Per Thread [30:26] = clamp(((reg_count + 31) >> 5) - 1, 0, 31) (0 -> 3 = 128 GRFs)
			if gen >=u mi.IntelGen.XE3 then
				val = mem32[desc + ComputeWalkerDesc.reg_count]
				if val == 0 then
					t0 = 3
				else
					t0 := val
					t0 = t0 + 31
					t0 = t0 >> 5
					t0 = t0 - 1
					if t0 >u 31 then
						t0 = 31
					end
				end
				t0 = t0 << 26
				idx := idd_off
				idx = idx + 2
				mem32[base + idx * 4] = t0
			end

			// IDD DW4: Binding Table Pointer [20:5]
			val = mem32[desc + ComputeWalkerDesc.binding_table_off]
			movi @t0, 0x1fffe0
			val = val & t0
			idx := idd_off
			idx = idx + 4
			mem32[base + idx * 4] = val

			// IDD DW5: Threads[9:0] | Logarithmic SLM[20:16] | BarrierEnable[21] (Gen12.5 only) | NumberOfBarriers[30:28]
			t0 := aux
			t0 = t0 >> 8
			if t0 ~= 0 then
				val := lanes_s
				val = val + 15
				val = val >> 4
				if val == 0 then
					val = 1
				end
			else
				val = mem32[desc + ComputeWalkerDesc.threads_per_tg]
			end
			val = val & 0x3ff
			t0 = mem32[desc + ComputeWalkerDesc.slm_bytes]
			if t0 == 0 then
				t1 = 0
			else
				t0 = t0 - 1
				t0 = t0 >> 10
				if t0 == 0 then
					t1 = 1
				elseif t0 <=u 1 then
					t1 = 2
				elseif t0 <=u 3 then
					t1 = 3
				elseif t0 <=u 7 then
					t1 = 4
				elseif t0 <=u 15 then
					t1 = 5
				elseif t0 <=u 31 then
					t1 = 6
				elseif t0 <=u 63 then
					t1 = 7
				elseif gen >=u mi.IntelGen.XE2 then
					if t0 <=u 95 then
						t1 = 10
					else
						t1 = 11
					end
				else
					t1 = 7
				end
			end
			t1 = t1 << 16
			val = val | t1

			t0 = mem32[desc + ComputeWalkerDesc.uses_barrier]
			if t0 ~= 0 then
				if gen <u mi.IntelGen.XE2 then
					movi @t1, (1 << 21) | (1 << 28)
				else
					movi @t1, 1 << 28
				end
				val = val | t1
			end
			idx := idd_off
			idx = idx + 5
			mem32[base + idx * 4] = val

			// InlineData at DW31..38 (Gen12.5, idd_off+13) or DW32..39 (Xe2/Xe3, idd_off+13)
			t0 = mem64[desc + ComputeWalkerDesc.arg_va]
			if t0 ~= 0 then
				idx := idd_off
				idx = idx + 13
				mem32[base + idx * 4] = t0
				t0 = t0 >> 32
				idx = idx + 1
				mem32[base + idx * 4] = t0
			end

			cur = cur + total_dw
			mem64[st + BatchStream.dwords] = cur
			res = gt.GPU_OK
			.done:
		end
		ret
	end

emit_compute_walker:
	do
		let gen @ abi.arg2
		gen = mi.IntelGen.GEN125
		tail_invoke emit_compute_walker_gen
	end

// Emits 9-dword Gen8/Gen9/Gen12.0 MEDIA_VFE_STATE (0x70000007).
emit_media_vfe_state:
	do
		let st @ abi.arg0, max_thr @ abi.arg1, urb_ent @ abi.arg2, curbe_sz @ abi.arg3, scratch_va @ abi.arg4, base @ abi.arg5
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 9 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		// DW0: MEDIA_VFE_STATE header
		movi @cap, mi.CMD_MEDIA_VFE_STATE_HDR
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW1..DW2: 48-bit Scratch Space Base Pointer [47:10]
		cap := scratch_va
		cap = cap & -1024
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap := scratch_va
		cap = cap >> 32
		cap = cap & 0xffff
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW3: Maximum Number of Threads [31:16] | Number of URB Entries [15:8]
		max_thr = max_thr & 0xffff
		max_thr = max_thr << 16
		urb_ent = urb_ent & 0xff
		cap := urb_ent
		cap = cap << 8
		max_thr = max_thr | cap
		mem32[base + cur * 4] = max_thr
		cur = cur + 1
		// DW4: 0
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW5: URB Entry Allocation Size [31:16] | CURBE Allocation Size [15:0]
		curbe_sz = curbe_sz & 0xffff
		if urb_ent ~= 0 then
			movi @cap, 2 << 16
			curbe_sz = curbe_sz | cap
		end
		mem32[base + cur * 4] = curbe_sz
		cur = cur + 1
		// DW6..DW8: Scoreboard (0)
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits 4-dword Gen8/Gen9/Gen12.0 MEDIA_CURBE_LOAD (0x70010002).
emit_media_curbe_load:
	do
		let st @ abi.arg0, curbe_len @ abi.arg1, curbe_off @ abi.arg2, base @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 4 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		movi @cap, mi.CMD_MEDIA_CURBE_LOAD_HDR
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		movi @cap, 0x1ffff
		curbe_len = curbe_len & cap
		mem32[base + cur * 4] = curbe_len
		cur = cur + 1
		curbe_off = curbe_off & -64
		mem32[base + cur * 4] = curbe_off
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits 4-dword Gen8/Gen9/Gen12.0 MEDIA_INTERFACE_DESCRIPTOR_LOAD (0x70020002).
emit_media_id_load:
	do
		let st @ abi.arg0, id_len @ abi.arg1, id_off @ abi.arg2, base @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 4 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		movi @cap, mi.CMD_MEDIA_ID_LOAD_HDR
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		movi @cap, 0x1ffff
		id_len = id_len & cap
		mem32[base + cur * 4] = id_len
		cur = cur + 1
		id_off = id_off & -64
		mem32[base + cur * 4] = id_off
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits 2-dword Gen8/Gen9/Gen12.0 MEDIA_STATE_FLUSH (0x70040000).
emit_media_state_flush:
	do
		let st @ abi.arg0, base @ abi.arg1
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 2 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		movi @cap, mi.CMD_MEDIA_STATE_FLUSH_HDR
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits 15-dword Gen8/Gen9/Gen12.0 GPGPU_WALKER (0x7105000d).
emit_gpgpu_walker:
	do
		let st @ abi.arg0, desc @ abi.arg1, base @ abi.arg2, val @ abi.arg3, tmp @ abi.arg4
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
		if base <u 15 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + BatchStream.base]
		// DW0: GPGPU_WALKER header (15 dwords, 0x7105000d)
		movi @val, mi.CMD_GPGPU_WALKER_HDR
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW1: Interface Descriptor Offset [5:0]
		val = mem32[desc + GpgpuWalkerDesc.idd_offset]
		val = val & 0x3f
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW2: Indirect Data Length [16:0]
		val = mem32[desc + GpgpuWalkerDesc.indirect_len]
		movi @tmp, 0x1ffff
		val = val & tmp
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW3: Indirect Data Start Address [31:6]
		val = mem32[desc + GpgpuWalkerDesc.indirect_va]
		val = val & -64
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW4: SIMD Size [31:30] | Thread Width Counter Maximum [5:0] (= threads_per_tg - 1)
		val = mem32[desc + GpgpuWalkerDesc.simd_size]
		movi @tmp, 0xc0000000
		val = val & tmp
		tmp = mem32[desc + GpgpuWalkerDesc.threads_per_tg]
		if tmp >u 0 then
			tmp = tmp - 1
		end
		tmp = tmp & 0x3f
		val = val | tmp
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW5..DW6: Thread Group ID Starting X (0), reserved (0)
		val = 0
		mem32[base + cur * 4] = val
		cur = cur + 1
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW7: Thread Group ID X Dimension
		val = mem32[desc + GpgpuWalkerDesc.grid_x]
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW8..DW9: Thread Group ID Starting Y (0), reserved (0)
		val = 0
		mem32[base + cur * 4] = val
		cur = cur + 1
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW10: Thread Group ID Y Dimension
		val = mem32[desc + GpgpuWalkerDesc.grid_y]
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW11: Thread Group ID Starting/Resume Z (0)
		val = 0
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW12: Thread Group ID Z Dimension
		val = mem32[desc + GpgpuWalkerDesc.grid_z]
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW13: Right Execution Mask (default 0xffffffff)
		val = mem32[desc + GpgpuWalkerDesc.right_mask]
		if val == 0 then
			movi @val, 0xffffffff
		end
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW14: Bottom Execution Mask (default 0xffffffff)
		val = mem32[desc + GpgpuWalkerDesc.bottom_mask]
		if val == 0 then
			movi @val, 0xffffffff
		end
		mem32[base + cur * 4] = val
		cur = cur + 1
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits STATE_COMPUTE_MODE: 2 dw (0x61050000) on Gen12.5, 3 dw (0x61050001) on Xe2/Xe3.
// On Xe3 (>=300), enables Variable Register Size Allocation (DW1[10] + mask DW1[26]).
emit_state_compute_mode:
	do
		let st @ abi.arg0, gen @ abi.arg1, base @ abi.arg2
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @cap, 0xffffffff
		gen = gen & cap
		cur = mem64[st + BatchStream.dwords]
		cap = mem64[st + BatchStream.cap]
		base := cap
		base = base - cur
		if gen >=u mi.IntelGen.XE2 then
			if base <u 3 then
				res = gt.GPU_ERR_OVERFLOW
				ret
			end
			base = mem64[st + BatchStream.base]
			movi @cap, mi.CMD_STATE_COMPUTE_MODE_XE2
			mem32[base + cur * 4] = cap
			cur = cur + 1
			if gen >=u mi.IntelGen.XE3 then
				movi @cap, (1 << 26) | (1 << 10)
			else
				cap = 0
			end
			mem32[base + cur * 4] = cap
			cur = cur + 1
			cap = 0
			mem32[base + cur * 4] = cap
			cur = cur + 1
		else
			if base <u 2 then
				res = gt.GPU_ERR_OVERFLOW
				ret
			end
			base = mem64[st + BatchStream.base]
			movi @cap, mi.CMD_STATE_COMPUTE_MODE_XE
			mem32[base + cur * 4] = cap
			cur = cur + 1
			cap = 0
			mem32[base + cur * 4] = cap
			cur = cur + 1
		end
		mem64[st + BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

end
