// std/gpu/amd/sdma.asm — Layer 1: Freestanding AMD RDNA 2 SDMA v5.2 Packet Emitter (6-ABI Portable)
// Dependencies: none (strictly Layer 1 freestanding, 0 bytes emitted on import, pin-safe).
// Emits SDMA v5.2 indirect buffer packets for AMDGPU_HW_IP_DMA ring submission:
//   - SDMA_OP_NOP (0)
//   - SDMA_OP_COPY / SUBOP_COPY_LINEAR (1 / 0, 7 dwords, chunked at 1 MiB, count = bytes - 1)
//   - SDMA_OP_CONST_FILL (11, fill_size=2 for 32-bit, 5 dwords, chunked at 1 MiB, count = bytes - 1)
//   - SDMA_OP_COPY / SUBOP_COPY_LINEAR_SUB_WINDOW (1 / 4, 13 dwords, 2D pitched sub-rect)
//   - SDMA_OP_TIMESTAMP / SUBOP_GET_GLOBAL_TIMESTAMP (13 / 2, 3 dwords)
//   - 8-dword IB end padding (required by AMDGPU SDMA v5.2 ring submission)
// All emitters validate capacity atomically before writing (never leave partial packets).

module_version 1, 0, 0

// ============================================================================
// SDMA v5.2 Opcodes, Sub-Opcodes & Constants
// ============================================================================

OP_NOP        = 0
OP_COPY       = 1
OP_CONST_FILL = 11
OP_TIMESTAMP  = 13

SUBOP_COPY_LINEAR            = 0
SUBOP_COPY_LINEAR_SUB_WINDOW = 4
SUBOP_TIMESTAMP_GET_GLOBAL   = 2

FILL_SIZE_32BIT = 2
COPY_MAX_CHUNK  = 0x00100000 // 1 MiB per packet (count = chunk - 1 fits 22-bit/30-bit hardware limit)
FILL_MAX_CHUNK  = 0x00100000 // 1 MiB per packet (4-byte aligned, count = chunk - 1)
IB_ALIGN_DWORDS = 8          // SDMA v5.2 IB length must be 8-dword aligned

HDR_NOP              = OP_NOP
HDR_COPY_LINEAR      = OP_COPY | (SUBOP_COPY_LINEAR << 8)
HDR_CONST_FILL32     = OP_CONST_FILL | (FILL_SIZE_32BIT << 30)
HDR_COPY_2D_BASE     = OP_COPY | (SUBOP_COPY_LINEAR_SUB_WINDOW << 8)
HDR_TIMESTAMP_GLOBAL = OP_TIMESTAMP | (SUBOP_TIMESTAMP_GET_GLOBAL << 8)

// ============================================================================
// Caller-Owned Stream & Descriptor Structs (Zero Hidden Allocations)
// ============================================================================

// Caller-owned SDMA command stream state (24 bytes)
struct AmdSdmaStream
	base:   u64                 // +0  pointer to caller u32[] command buffer
	dwords: u64                 // +8  dwords written so far
	cap:    u64                 // +16 capacity in dwords
end
assert AmdSdmaStream.SIZE == 24
assert AmdSdmaStream.dwords == 8
assert AmdSdmaStream.cap == 16

// 2D pitched linear sub-window copy descriptor (56 bytes)
struct AmdSdmaCopy2d
	src_va:       u64           // +0  source surface base GPU VA
	dst_va:       u64           // +8  destination surface base GPU VA
	src_x:        u32           // +16 source X offset in elements (0..16383)
	src_y:        u32           // +20 source Y offset in rows (0..16383)
	src_pitch:    u32           // +24 source row pitch in elements (>= 1)
	dst_x:        u32           // +28 destination X offset in elements (0..16383)
	dst_y:        u32           // +32 destination Y offset in rows (0..16383)
	dst_pitch:    u32           // +36 destination row pitch in elements (>= 1)
	width:        u32           // +40 copy width in elements (1..16384)
	height:       u32           // +44 copy height in rows (1..16384)
	element_log2: u32           // +48 log2(bytes_per_element): 0=1B, 1=2B, 2=4B, 3=8B, 4=16B
	_pad0:        u32           // +52
end
assert AmdSdmaCopy2d.SIZE == 56
assert AmdSdmaCopy2d.src_x == 16
assert AmdSdmaCopy2d.dst_x == 28
assert AmdSdmaCopy2d.width == 40
assert AmdSdmaCopy2d.element_log2 == 48

// ============================================================================
// Machine-Checkable 6-ABI Pin-Safe Contracts
// ============================================================================

// hydro: function init(stream: *AmdSdmaStream, base: *u32, cap_dwords: u64): *AmdSdmaStream
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function len_bytes(stream: *const AmdSdmaStream): u64
contract len_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_nop(stream: *AmdSdmaStream, count_dwords: u32): i64
contract emit_nop
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_copy_linear(stream: *AmdSdmaStream, dst_va: u64, src_va: u64, size_bytes: u64): i64
contract emit_copy_linear
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function emit_fill_u32(stream: *AmdSdmaStream, dst_va: u64, size_bytes: u64, fill_value: u32): i64
contract emit_fill_u32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function emit_copy_2d(stream: *AmdSdmaStream, desc: *const AmdSdmaCopy2d): i64
contract emit_copy_2d
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 32
	stack_net 0
end

// hydro: function emit_timestamp(stream: *AmdSdmaStream, dst_va: u64): i64
contract emit_timestamp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pad_end(stream: *AmdSdmaStream): i64
contract pad_end
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// init(arg0=AmdSdmaStream* st, arg1=u32* base, arg2=cap_dwords) -> ret0=st (or 0 if null)
init:
	do
		let st @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
		let t0 @ abi.t0, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		mem64[st + AmdSdmaStream.base] = buf
		t0 = 0
		mem64[st + AmdSdmaStream.dwords] = t0
		mem64[st + AmdSdmaStream.cap] = cap
		res := st
		ret
	end

// len_bytes(arg0=const AmdSdmaStream* st) -> ret0=bytes written (dwords * 4)
len_bytes:
	do
		let st @ abi.arg0, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		res = mem64[st + AmdSdmaStream.dwords]
		res <<= 2
		ret
	end

// emit_nop(arg0=AmdSdmaStream* st, arg1=u32 count_dwords) -> ret0=1/0
emit_nop:
	do
		let st @ abi.arg0, cnt @ abi.arg1
		let dw @ abi.arg2, ndw @ abi.arg3
		let ptr @ abi.t0, zero @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		ptr = mem64[st + AmdSdmaStream.base]
		if ptr == 0 then
			res = 0
			ret
		end
		cnt:32 = cnt:32
		if cnt == 0 then
			res = 1
			ret
		end
		dw = mem64[st + AmdSdmaStream.dwords]
		ndw := dw
		ndw += cnt
		if ndw <u dw then
			res = 0
			ret
		end
		zero = mem64[st + AmdSdmaStream.cap]
		if ndw >u zero then
			res = 0
			ret
		end
		dw <<= 2
		ptr += dw
		zero:32 = HDR_NOP
		while cnt ~= 0 do
			mem32[ptr] = zero:32
			ptr += 4
			cnt -= 1
		end
		mem64[st + AmdSdmaStream.dwords] = ndw
		res = 1
		ret
	end

// emit_copy_linear(arg0=AmdSdmaStream* st, arg1=dst_va, arg2=src_va, arg3=size_bytes) -> ret0=1/0
// Emits one or more 7-dword SDMA v5.2 COPY_LINEAR packets, chunked at SDMA_COPY_MAX_CHUNK (1 MiB).
// Packet layout: [SDMA_HDR_COPY_LINEAR, chunk_bytes - 1, 0, src_lo, src_hi, dst_lo, dst_hi].
// Atomically rolls back stream->dwords on capacity overflow.
emit_copy_linear:
	do
		let st @ abi.arg0, dst @ abi.arg1, src @ abi.arg2, rem @ abi.arg3
		let saved_dw @ abi.s0, base @ abi.s1, chunk @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			if st == 0 then
				res = 0
				goto .done
			end
			if dst == 0 then
				res = 0
				goto .done
			end
			if src == 0 then
				res = 0
				goto .done
			end
			if rem == 0 then
				res = 0
				goto .done
			end
			base = mem64[st + AmdSdmaStream.base]
			if base == 0 then
				res = 0
				goto .done
			end
			saved_dw = mem64[st + AmdSdmaStream.dwords]

			while rem ~= 0 do
				t0 = mem64[st + AmdSdmaStream.dwords]
				t1 := t0
				t1 += 7
				chunk = mem64[st + AmdSdmaStream.cap]
				if t1 >u chunk then
					mem64[st + AmdSdmaStream.dwords] = saved_dw
					res = 0
					goto .done
				end
				movi @chunk, COPY_MAX_CHUNK
				if rem <=u chunk then
					chunk := rem
				end
				mem64[st + AmdSdmaStream.dwords] = t1
				t0 <<= 2
				t0 += base
				t1:32 = HDR_COPY_LINEAR
				mem32[t0 + 0] = t1:32
				t1 := chunk
				t1 -= 1
				mem32[t0 + 4] = t1:32       // count = chunk_bytes - 1
				t1:32 = 0
				mem32[t0 + 8] = t1:32       // parameter = 0
				mem32[t0 + 12] = src:32     // src_lo
				t1 := src
				t1 >>= 32
				mem32[t0 + 16] = t1:32      // src_hi
				mem32[t0 + 20] = dst:32     // dst_lo
				t1 := dst
				t1 >>= 32
				mem32[t0 + 24] = t1:32      // dst_hi
				src += chunk
				dst += chunk
				rem -= chunk
			end

			res = 1
			.done:
		end
		ret
	end

// emit_fill_u32(arg0=AmdSdmaStream* st, arg1=dst_va, arg2=size_bytes, arg3=fill_u32) -> ret0=1/0
// Emits one or more 5-dword SDMA v5.2 CONST_FILL (32-bit dword fill) packets, chunked at 1 MiB.
// Packet layout: [(2 << 30) | 11, dst_lo, dst_hi, fill_u32, chunk_bytes - 1].
// Atomically rolls back stream->dwords on capacity overflow.
emit_fill_u32:
	do
		let st @ abi.arg0, dst @ abi.arg1, rem @ abi.arg2, fval @ abi.arg3
		let saved_dw @ abi.s0, base @ abi.s1, chunk @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			if st == 0 then
				res = 0
				goto .done
			end
			if dst == 0 then
				res = 0
				goto .done
			end
			t0 := dst
			t0 &= 3
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			if rem == 0 then
				res = 0
				goto .done
			end
			t0 := rem
			t0 &= 3
			if t0 ~= 0 then
				res = 0
				goto .done
			end
			base = mem64[st + AmdSdmaStream.base]
			if base == 0 then
				res = 0
				goto .done
			end
			saved_dw = mem64[st + AmdSdmaStream.dwords]

			while rem ~= 0 do
				t0 = mem64[st + AmdSdmaStream.dwords]
				t1 := t0
				t1 += 5
				chunk = mem64[st + AmdSdmaStream.cap]
				if t1 >u chunk then
					mem64[st + AmdSdmaStream.dwords] = saved_dw
					res = 0
					goto .done
				end
				movi @chunk, FILL_MAX_CHUNK
				if rem <=u chunk then
					chunk := rem
				end
				mem64[st + AmdSdmaStream.dwords] = t1
				t0 <<= 2
				t0 += base
				movi @t1:32, HDR_CONST_FILL32
				mem32[t0 + 0] = t1:32       // (2 << 30) | 11
				mem32[t0 + 4] = dst:32      // dst_lo
				t1 := dst
				t1 >>= 32
				mem32[t0 + 8] = t1:32       // dst_hi
				mem32[t0 + 12] = fval:32    // fill_u32
				t1 := chunk
				t1 -= 1
				mem32[t0 + 16] = t1:32      // count = chunk_bytes - 1
				dst += chunk
				rem -= chunk
			end

			res = 1
			.done:
		end
		ret
	end

// emit_copy_2d(arg0=AmdSdmaStream* st, arg1=const AmdSdmaCopy2d* desc) -> ret0=1/0
// Emits a 13-dword SDMA v5.2 COPY_LINEAR_SUB_WINDOW (sub_op=4) 2D pitched sub-rect copy packet.
emit_copy_2d:
	do
		let st @ abi.arg0, desc @ abi.arg1
		let ptr @ abi.arg2, ndw @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let src_p @ abi.s0, dst_p @ abi.s1
		frame save abi.s0, abi.s1, align 16
			if st == 0 then
				res = 0
				goto .done
			end
			if desc == 0 then
				res = 0
				goto .done
			end
			ptr = mem64[st + AmdSdmaStream.base]
			if ptr == 0 then
				res = 0
				goto .done
			end
			t0 = mem64[desc + AmdSdmaCopy2d.src_va]
			if t0 == 0 then
				res = 0
				goto .done
			end
			t0 = mem64[desc + AmdSdmaCopy2d.dst_va]
			if t0 == 0 then
				res = 0
				goto .done
			end
			src_p:32 = mem32[desc + AmdSdmaCopy2d.src_pitch]
			if src_p:32 == 0 then
				res = 0
				goto .done
			end
			dst_p:32 = mem32[desc + AmdSdmaCopy2d.dst_pitch]
			if dst_p:32 == 0 then
				res = 0
				goto .done
			end
			movi @t1:32, 16384
			t0:32 = mem32[desc + AmdSdmaCopy2d.width]
			if t0:32 == 0 then
				res = 0
				goto .done
			end
			if t0:32 >u t1:32 then
				res = 0
				goto .done
			end
			t0:32 = mem32[desc + AmdSdmaCopy2d.height]
			if t0:32 == 0 then
				res = 0
				goto .done
			end
			if t0:32 >u t1:32 then
				res = 0
				goto .done
			end
			t0:32 = mem32[desc + AmdSdmaCopy2d.element_log2]
			if t0:32 >u 4 then
				res = 0
				goto .done
			end

			t0 = mem64[st + AmdSdmaStream.dwords]
			ndw := t0
			ndw += 13
			t1 = mem64[st + AmdSdmaStream.cap]
			if ndw >u t1 then
				res = 0
				goto .done
			end
			t0 <<= 2
			ptr += t0

			// DW0: (element_log2 << 29) | (4 << 8) | 1
			t0:32 = mem32[desc + AmdSdmaCopy2d.element_log2]
			t0:32 <<= 29
			movi @t1:32, HDR_COPY_2D_BASE
			t0:32 |= t1:32
			mem32[ptr + 0] = t0:32

			// DW1..DW2: src_va_lo, src_va_hi
			t0 = mem64[desc + AmdSdmaCopy2d.src_va]
			mem32[ptr + 4] = t0:32
			t0 >>= 32
			mem32[ptr + 8] = t0:32

			// DW3: (src_y << 16) | src_x
			t0:32 = mem32[desc + AmdSdmaCopy2d.src_y]
			t0:32 <<= 16
			t1:32 = mem32[desc + AmdSdmaCopy2d.src_x]
			t1:32 &= 0x3fff
			t0:32 |= t1:32
			mem32[ptr + 12] = t0:32

			// DW4: ((src_pitch - 1) << 13) | src_z(0)
			src_p:32 -= 1
			src_p:32 <<= 13
			mem32[ptr + 16] = src_p:32

			// DW5: src_slice_pitch - 1 (0 for 2D)
			t0:32 = 0
			mem32[ptr + 20] = t0:32

			// DW6..DW7: dst_va_lo, dst_va_hi
			t0 = mem64[desc + AmdSdmaCopy2d.dst_va]
			mem32[ptr + 24] = t0:32
			t0 >>= 32
			mem32[ptr + 28] = t0:32

			// DW8: (dst_y << 16) | dst_x
			t0:32 = mem32[desc + AmdSdmaCopy2d.dst_y]
			t0:32 <<= 16
			t1:32 = mem32[desc + AmdSdmaCopy2d.dst_x]
			t1:32 &= 0x3fff
			t0:32 |= t1:32
			mem32[ptr + 32] = t0:32

			// DW9: ((dst_pitch - 1) << 13) | dst_z(0)
			dst_p:32 -= 1
			dst_p:32 <<= 13
			mem32[ptr + 36] = dst_p:32

			// DW10: dst_slice_pitch - 1 (0 for 2D)
			t0:32 = 0
			mem32[ptr + 40] = t0:32

			// DW11: ((height - 1) << 16) | (width - 1)
			t0:32 = mem32[desc + AmdSdmaCopy2d.height]
			t0:32 -= 1
			t0:32 <<= 16
			t1:32 = mem32[desc + AmdSdmaCopy2d.width]
			t1:32 -= 1
			t0:32 |= t1:32
			mem32[ptr + 44] = t0:32

			// DW12: rect_z - 1 = 0, dst_swap = 0, src_swap = 0
			t0:32 = 0
			mem32[ptr + 48] = t0:32

			mem64[st + AmdSdmaStream.dwords] = ndw
			res = 1
			.done:
		end
		ret
	end

// emit_timestamp(arg0=AmdSdmaStream* st, arg1=dst_va) -> ret0=1/0
// Emits a 3-dword SDMA v5.2 TIMESTAMP (SUBOP_GET_GLOBAL_TIMESTAMP=2) packet.
// Writes a 64-bit monotonic GPU timestamp to 8-byte aligned dst_va.
emit_timestamp:
	do
		let st @ abi.arg0, dst @ abi.arg1
		let dw @ abi.arg2, ndw @ abi.arg3
		let ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		if dst == 0 then
			res = 0
			ret
		end
		scr := dst
		scr &= 7
		if scr ~= 0 then
			res = 0
			ret
		end
		ptr = mem64[st + AmdSdmaStream.base]
		if ptr == 0 then
			res = 0
			ret
		end
		dw = mem64[st + AmdSdmaStream.dwords]
		ndw := dw
		ndw += 3
		scr = mem64[st + AmdSdmaStream.cap]
		if ndw >u scr then
			res = 0
			ret
		end
		dw <<= 2
		ptr += dw
		movi @scr:32, HDR_TIMESTAMP_GLOBAL
		mem32[ptr + 0] = scr:32     // (2 << 8) | 13
		mem32[ptr + 4] = dst:32     // dst_lo
		scr := dst
		scr >>= 32
		mem32[ptr + 8] = scr:32     // dst_hi
		mem64[st + AmdSdmaStream.dwords] = ndw
		res = 1
		ret
	end

// pad_end(arg0=AmdSdmaStream* st) -> ret0=1/0
// Pads stream to an 8-dword boundary with SDMA_OP_NOP (0) as required by AMDGPU SDMA v5.2.
pad_end:
	do
		let st @ abi.arg0, rem @ abi.arg1
		let dw @ abi.arg2, ndw @ abi.arg3
		let ptr @ abi.t0, zero @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = 0
			ret
		end
		ptr = mem64[st + AmdSdmaStream.base]
		if ptr == 0 then
			res = 0
			ret
		end
		dw = mem64[st + AmdSdmaStream.dwords]
		rem := dw
		rem &= 7
		if rem == 0 then
			res = 1
			ret
		end
		zero = 8
		zero -= rem
		rem := zero                 // pad_count = 8 - (dwords & 7)
		ndw := dw
		ndw += rem
		zero = mem64[st + AmdSdmaStream.cap]
		if ndw >u zero then
			res = 0
			ret
		end
		dw <<= 2
		ptr += dw
		zero:32 = HDR_NOP
		while rem ~= 0 do
			mem32[ptr] = zero:32
			ptr += 4
			rem -= 1
		end
		mem64[st + AmdSdmaStream.dwords] = ndw
		res = 1
		ret
	end

end
