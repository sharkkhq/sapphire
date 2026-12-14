// std/gpu/nvidia/cmd.asm — Layer 1: NVIDIA Pushbuffer, GPFIFO, Host Semaphore & Copy Engine Builder
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/nvidia/regs.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.

module_version 1, 0, 0

import "../types.asm" as gt
import "./regs.asm" as nvr

// ============================================================================
// Pushbuffer Stream State (24 bytes)
// ============================================================================

struct PushStream
	base:   u64 // +0  CPU pointer to pushbuffer memory
	cap_dw: u32 // +8  capacity in 32-bit dwords
	pos_dw: u32 // +12 current dword cursor
	err:    i32 // +16 sticky error (0 or GPU_ERR_OVERFLOW)
	_pad0:  u32 // +20
end
assert PushStream.SIZE == 24

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function init(stream: *PushStream, buf: *u8, cap_bytes: u64): i64
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function bytes_used(stream: *const PushStream): u64
contract bytes_used
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function method_hdr(op: u32, subch: u32, method_byte_off: u32, count_or_imm: u32): u32
contract method_hdr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode_gpfifo(va: u64, len_bytes: u32, w1_flags: u32): u64
contract encode_gpfifo
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function reserve_dwords(stream: *PushStream, need_dw: u32): i64
contract reserve_dwords
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function push_dw(stream: *PushStream, val32: u32): i64
contract push_dw
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function immd(stream: *PushStream, subch: u32, method_off: u32, imm13: u32): i64
contract immd
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function inc1(stream: *PushStream, subch: u32, method_off: u32, v0: u32): i64
contract inc1
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function inc2(stream: *PushStream, subch: u32, method_off: u32, v0: u32, v1: u32): i64
contract inc2
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function inc3(stream: *PushStream, subch: u32, method_off: u32, v0: u32, v1: u32, v2: u32): i64
contract inc3
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function set_object(stream: *PushStream, subch: u32, class_id: u32): i64
contract set_object
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function host_sem64_release(stream: *PushStream, va: u64, payload64: u64): i64
contract host_sem64_release
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ce_memcpy(stream: *PushStream, src_va: u64, dst_va: u64, len_bytes: u32): i64
contract ce_memcpy
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ce_sem32_release(stream: *PushStream, va: u64, payload32: u32): i64
contract ce_sem32_release
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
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
		let ta @ abi.t0, rv @ abi.ret0
		if st == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		if buf == 0 then
			rv = gt.GPU_ERR_INVALID
			ret
		end
		mem64[st + PushStream.base] = buf
		ta := cap
		ta = ta >> 2
		mem32[st + PushStream.cap_dw] = ta
		ta = 0
		mem32[st + PushStream.pos_dw] = ta
		mem32[st + PushStream.err] = ta
		rv = 0
		ret
	end

bytes_used:
	do
		let st @ abi.arg0, ta @ abi.t0, rv @ abi.ret0
		ta = mem32[st + PushStream.pos_dw]
		ta = ta << 2
		rv := ta
		ret
	end

method_hdr:
	do
		let op @ abi.arg0, subch @ abi.arg1, moff @ abi.arg2, cnt @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta := op
		ta = ta & 7
		ta = ta << nvr.PB_OP_SHIFT
		tb := cnt
		tb = tb & nvr.PB_MAX_COUNT
		tb = tb << nvr.PB_COUNT_SHIFT
		ta = ta | tb
		tb := subch
		tb = tb & 7
		tb = tb << nvr.PB_SUBCH_SHIFT
		ta = ta | tb
		tb := moff
		tb = tb >> 2
		tb = tb & 0xfff
		ta = ta | tb
		rv := ta
		ret
	end

// encode_gpfifo(va: u64, len_bytes: u32, w1_flags: u32) -> u64
// word0 = va[31:2] << 2
// word1 = va[39:32] | w1_flags | ((len_bytes >> 2) << 10)
encode_gpfifo:
	do
		let va @ abi.arg0, len_b @ abi.arg1, flg @ abi.arg2
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		// word0 in ta[31:0]
		ta := va
		movi @tb, 0xfffffffc
		ta = ta & tb
		// word1 in tb[31:0]
		tb := va
		tb = tb >> 32
		tb = tb & 0xff
		tb = tb | flg
		rv := len_b
		rv = rv >> 2
		rv = rv & nvr.GPFIFO_W1_LEN_MAX
		rv = rv << nvr.GPFIFO_W1_LEN_SHIFT
		tb = tb | rv
		tb = tb << 32
		rv := ta
		rv = rv | tb
		ret
	end

reserve_dwords:
	do
		let st @ abi.arg0, need @ abi.arg1
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + need
		tb = mem32[st + PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		rv = 0
		ret
	end

push_dw:
	do
		let st @ abi.arg0, val @ abi.arg1
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		tb = mem32[st + PushStream.cap_dw]
		if ta >=u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		tb := ta
		tb = tb << 2
		ta = mem64[st + PushStream.base]
		ta = ta + tb
		mem32[ta] = val
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + 1
		mem32[st + PushStream.pos_dw] = ta
		rv = 0
		ret
	end

immd:
	do
		let st @ abi.arg0, subch @ abi.arg1, moff @ abi.arg2, imm13 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		tb = mem32[st + PushStream.cap_dw]
		if ta >=u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		movi @ta, nvr.PB_OP_IMMD << nvr.PB_OP_SHIFT
		tb := imm13
		tb = tb & nvr.PB_MAX_COUNT
		tb = tb << nvr.PB_COUNT_SHIFT
		ta = ta | tb
		tb := subch
		tb = tb & 7
		tb = tb << nvr.PB_SUBCH_SHIFT
		ta = ta | tb
		tb := moff
		tb = tb >> 2
		tb = tb & 0xfff
		ta = ta | tb
		tb = mem32[st + PushStream.pos_dw]
		tb = tb + 1
		mem32[st + PushStream.pos_dw] = tb
		tb = tb - 1
		tb = tb << 2
		rv = mem64[st + PushStream.base]
		rv = rv + tb
		mem32[rv] = ta
		rv = 0
		ret
	end

inc1:
	do
		let st @ abi.arg0, subch @ abi.arg1, moff @ abi.arg2, val0 @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + 2
		tb = mem32[st + PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (1 << nvr.PB_COUNT_SHIFT)
		tb := subch
		tb = tb & 7
		tb = tb << nvr.PB_SUBCH_SHIFT
		ta = ta | tb
		tb := moff
		tb = tb >> 2
		tb = tb & 0xfff
		ta = ta | tb
		tb = mem32[st + PushStream.pos_dw]
		tb = tb + 2
		mem32[st + PushStream.pos_dw] = tb
		tb = tb - 2
		tb = tb << 2
		rv = mem64[st + PushStream.base]
		rv = rv + tb
		mem32[rv] = ta
		mem32[rv + 4] = val0
		rv = 0
		ret
	end

inc2:
	do
		let st @ abi.arg0, subch @ abi.arg1, moff @ abi.arg2
		let val0 @ abi.arg3, val1 @ abi.arg4
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + 3
		tb = mem32[st + PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (2 << nvr.PB_COUNT_SHIFT)
		tb := subch
		tb = tb & 7
		tb = tb << nvr.PB_SUBCH_SHIFT
		ta = ta | tb
		tb := moff
		tb = tb >> 2
		tb = tb & 0xfff
		ta = ta | tb
		tb = mem32[st + PushStream.pos_dw]
		tb = tb + 3
		mem32[st + PushStream.pos_dw] = tb
		tb = tb - 3
		tb = tb << 2
		rv = mem64[st + PushStream.base]
		rv = rv + tb
		mem32[rv] = ta
		mem32[rv + 4] = val0
		mem32[rv + 8] = val1
		rv = 0
		ret
	end

inc3:
	do
		let st @ abi.arg0, subch @ abi.arg1, moff @ abi.arg2
		let val0 @ abi.arg3, val1 @ abi.arg4, val2 @ abi.arg5
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + 4
		tb = mem32[st + PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (3 << nvr.PB_COUNT_SHIFT)
		tb := subch
		tb = tb & 7
		tb = tb << nvr.PB_SUBCH_SHIFT
		ta = ta | tb
		tb := moff
		tb = tb >> 2
		tb = tb & 0xfff
		ta = ta | tb
		tb = mem32[st + PushStream.pos_dw]
		tb = tb + 4
		mem32[st + PushStream.pos_dw] = tb
		tb = tb - 4
		tb = tb << 2
		rv = mem64[st + PushStream.base]
		rv = rv + tb
		mem32[rv] = ta
		mem32[rv + 4] = val0
		mem32[rv + 8] = val1
		mem32[rv + 12] = val2
		rv = 0
		ret
	end

set_object:
	do
		let a2 @ abi.arg2, a3 @ abi.arg3
		a3 := a2
		a2 = nvr.MTH_SET_OBJECT
		tail_invoke inc1
	end

// host_sem64_release(stream, va, payload64) -> i64
// Atomic 6-dword write on subch 0: INC(0x005c, 5) + {addr_lo, addr_hi, pay_lo, pay_hi, EXEC_RELEASE_WFI64}
host_sem64_release:
	do
		let st @ abi.arg0, va @ abi.arg1, pay @ abi.arg2
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + 6
		tb = mem32[st + PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		tb = mem32[st + PushStream.pos_dw]
		tb = tb + 6
		mem32[st + PushStream.pos_dw] = tb
		tb = tb - 6
		tb = tb << 2
		rv = mem64[st + PushStream.base]
		rv = rv + tb
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (5 << nvr.PB_COUNT_SHIFT) | (nvr.Subchannel.GRAPHICS << nvr.PB_SUBCH_SHIFT) | (nvr.MTH_HOST_SEM_ADDR_LO >> 2)
		mem32[rv] = ta
		mem32[rv + 4] = va
		ta := va
		ta = ta >> 32
		mem32[rv + 8] = ta
		mem32[rv + 12] = pay
		ta := pay
		ta = ta >> 32
		mem32[rv + 16] = ta
		movi @ta, nvr.HOST_SEM_EXEC_RELEASE_WFI64
		mem32[rv + 20] = ta
		rv = 0
		ret
	end

// ce_memcpy(stream, src_va, dst_va, len_bytes) -> i64
// Atomic 9-dword Copy Engine pipelined linear copy on SUBCH_COPY (4).
ce_memcpy:
	do
		let st @ abi.arg0, src_va @ abi.arg1, dst_va @ abi.arg2, len_b @ abi.arg3
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + 9
		tb = mem32[st + PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		tb = mem32[st + PushStream.pos_dw]
		tb = tb + 9
		mem32[st + PushStream.pos_dw] = tb
		tb = tb - 9
		tb = tb << 2
		rv = mem64[st + PushStream.base]
		rv = rv + tb
		// INC(SUBCH_COPY, 0x0400, 4): OFFSET_IN_HI/LO, OFFSET_OUT_HI/LO
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (4 << nvr.PB_COUNT_SHIFT) | (nvr.Subchannel.COPY << nvr.PB_SUBCH_SHIFT) | (nvr.MTH_CE_OFFSET_IN_UPPER >> 2)
		mem32[rv] = ta
		ta := src_va
		ta = ta >> 32
		mem32[rv + 4] = ta
		mem32[rv + 8] = src_va
		ta := dst_va
		ta = ta >> 32
		mem32[rv + 12] = ta
		mem32[rv + 16] = dst_va
		// INC(SUBCH_COPY, 0x0418, 1): LINE_LENGTH_IN
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (1 << nvr.PB_COUNT_SHIFT) | (nvr.Subchannel.COPY << nvr.PB_SUBCH_SHIFT) | (nvr.MTH_CE_LINE_LENGTH_IN >> 2)
		mem32[rv + 20] = ta
		mem32[rv + 24] = len_b
		// INC(SUBCH_COPY, 0x0300, 1): LAUNCH_DMA = CE_DMA_MEMCOPY_PIPELINED
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (1 << nvr.PB_COUNT_SHIFT) | (nvr.Subchannel.COPY << nvr.PB_SUBCH_SHIFT) | (nvr.MTH_CE_LAUNCH_DMA >> 2)
		mem32[rv + 28] = ta
		movi @ta, nvr.CE_DMA_MEMCOPY_PIPELINED
		mem32[rv + 32] = ta
		rv = 0
		ret
	end

// ce_sem32_release(stream, va, payload32) -> i64
// Atomic 6-dword Copy Engine 1-word semaphore release on SUBCH_COPY (4).
ce_sem32_release:
	do
		let st @ abi.arg0, va @ abi.arg1, pay @ abi.arg2
		let ta @ abi.t0, tb @ abi.t1, rv @ abi.ret0
		ta = mem32[st + PushStream.err]
		if ta ~= 0 then
			rv = sext32(ta)
			ret
		end
		ta = mem32[st + PushStream.pos_dw]
		ta = ta + 6
		tb = mem32[st + PushStream.cap_dw]
		if ta >u tb then
			ta = gt.GPU_ERR_OVERFLOW
			mem32[st + PushStream.err] = ta
			rv = gt.GPU_ERR_OVERFLOW
			ret
		end
		tb = mem32[st + PushStream.pos_dw]
		tb = tb + 6
		mem32[st + PushStream.pos_dw] = tb
		tb = tb - 6
		tb = tb << 2
		rv = mem64[st + PushStream.base]
		rv = rv + tb
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (3 << nvr.PB_COUNT_SHIFT) | (nvr.Subchannel.COPY << nvr.PB_SUBCH_SHIFT) | (nvr.MTH_CE_SET_SEM_A >> 2)
		mem32[rv] = ta
		ta := va
		ta = ta >> 32
		mem32[rv + 4] = ta
		mem32[rv + 8] = va
		mem32[rv + 12] = pay
		movi @ta, (nvr.PB_OP_INC << nvr.PB_OP_SHIFT) | (1 << nvr.PB_COUNT_SHIFT) | (nvr.Subchannel.COPY << nvr.PB_SUBCH_SHIFT) | (nvr.MTH_CE_LAUNCH_DMA >> 2)
		mem32[rv + 16] = ta
		movi @ta, nvr.CE_DMA_SEM_RELEASE_ONE_WORD
		mem32[rv + 20] = ta
		rv = 0
		ret
	end
end
