// std/compress/corphish/format.asm — Layer 1: Corphish (CRPH) v1.0 Framing, Constants & Seek Table
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Wire Format Constants
// ============================================================================

MAGIC               = 0x48505243
SEEK_MAGIC          = 0x4B454553
VERSION             = 1

MIN_QLOG            = 15
MAX_QLOG            = 20
DEFAULT_QLOG        = 17
MAX_WINDOW          = 8388608

FRAME_HEADER_SIZE   = 16
QUANTUM_HEADER_SIZE = 6
QUANTUM_CRC_SIZE    = 4
FRAME_CHECKSUM_SIZE = 4
SEEK_TRAILER_SIZE   = 8

FLAG_FRAME_CHECKSUM = 1
FLAG_SEEK_TABLE     = 2
FLAG_INDEPENDENT    = 4
FLAG_QUANTUM_CRC    = 8

QFLAG_SUB_LITERAL   = 1
QFLAG_RESET_HISTORY = 16

enum Tier
	RAW = 0
	RLE
	AQUA_JET
	WATER_GUN
	VICE_GRIP
	CRAB_HAMMER
	ENDEAVOR
end

TIER_RAW            = Tier.RAW
TIER_RLE            = Tier.RLE
TIER_AQUA_JET       = Tier.AQUA_JET
TIER_WATER_GUN      = Tier.WATER_GUN
TIER_VICE_GRIP      = Tier.VICE_GRIP
TIER_CRAB_HAMMER    = Tier.CRAB_HAMMER
TIER_ENDEAVOR       = Tier.ENDEAVOR

enum Facade
	NONE = 0
	DELTA1
	DELTA2
	DELTA4
	SHUFFLE2
	SHUFFLE4
	SHUFFLE8
	BCJ_X86
	BCJ_A64
	BCN_8B
	BCN_16B
end

FACADE_NONE         = Facade.NONE
FACADE_DELTA1       = Facade.DELTA1
FACADE_DELTA2       = Facade.DELTA2
FACADE_DELTA4       = Facade.DELTA4
FACADE_SHUFFLE2     = Facade.SHUFFLE2
FACADE_SHUFFLE4     = Facade.SHUFFLE4
FACADE_SHUFFLE8     = Facade.SHUFFLE8
FACADE_BCJ_X86      = Facade.BCJ_X86
FACADE_BCJ_A64      = Facade.BCJ_A64
FACADE_BCN_8B       = Facade.BCN_8B
FACADE_BCN_16B      = Facade.BCN_16B

// ============================================================================
// Structs (layout=c)
// ============================================================================

struct FrameHeader, layout=c
	uncompressed_size: u64
	flags: u8
	quantum_log: u8
	version: u8
	_pad: u8[5]
end

assert FrameHeader.uncompressed_size == 0
assert FrameHeader.flags == 8
assert FrameHeader.quantum_log == 9
assert FrameHeader.version == 10
assert FrameHeader._pad == 11
assert FrameHeader.SIZE == 16
assert FrameHeader.ALIGN == 8

struct QuantumHeader, layout=c
	tier_id: u8
	facade_id: u8
	qflags: u8
	_pad: u8
	comp_len: u32
end

assert QuantumHeader.tier_id == 0
assert QuantumHeader.facade_id == 1
assert QuantumHeader.qflags == 2
assert QuantumHeader._pad == 3
assert QuantumHeader.comp_len == 4
assert QuantumHeader.SIZE == 8
assert QuantumHeader.ALIGN == 4

struct SeekInfo, layout=c
	quantum_offset: u64
	quantum_wire_len: u32
	raw_len: u32
end

assert SeekInfo.quantum_offset == 0
assert SeekInfo.quantum_wire_len == 8
assert SeekInfo.raw_len == 12
assert SeekInfo.SIZE == 16
assert SeekInfo.ALIGN == 8

struct CorphishEncParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	tier: u32
	effort: u32
	flags: u32
	quantum_log: u32
	facade_mode: u32
	lambda: u32
end

assert CorphishEncParams.src == 0
assert CorphishEncParams.src_len == 8
assert CorphishEncParams.dst == 16
assert CorphishEncParams.dst_cap == 24
assert CorphishEncParams.scratch == 32
assert CorphishEncParams.scratch_len == 40
assert CorphishEncParams.tier == 48
assert CorphishEncParams.effort == 52
assert CorphishEncParams.flags == 56
assert CorphishEncParams.quantum_log == 60
assert CorphishEncParams.facade_mode == 64
assert CorphishEncParams.lambda == 68
assert CorphishEncParams.SIZE == 72
assert CorphishEncParams.ALIGN == 8

struct CorphishDecParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
end

assert CorphishDecParams.src == 0
assert CorphishDecParams.src_len == 8
assert CorphishDecParams.dst == 16
assert CorphishDecParams.dst_cap == 24
assert CorphishDecParams.scratch == 32
assert CorphishDecParams.scratch_len == 40
assert CorphishDecParams.SIZE == 48
assert CorphishDecParams.ALIGN == 8

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function decompress_scratch_size(qlog: u32): usize
contract decompress_scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function num_quanta(uncompressed_size: u64, qlog: u32): u64
contract num_quanta
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress_bound(src_len: usize, qlog: u32): usize
contract compress_bound
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function write_frame_header(dst: *u8, dst_cap: usize, hdr: *const FrameHeader): bool
contract write_frame_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function parse_frame_header(src: *const u8, src_len: usize, out_hdr: *FrameHeader): bool
contract parse_frame_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function write_quantum_header(dst: *u8, dst_cap: usize, qh: *const QuantumHeader): bool
contract write_quantum_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_quantum_header(src: *const u8, src_len: usize, out_qh: *QuantumHeader): bool
contract parse_quantum_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function seek_quantum(src: *const u8, src_len: usize, q_idx: u32, out_info: *SeekInfo): bool
contract seek_quantum
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Returns 2 * (1 << qlog) + 32768 for qlog in 15..20, or 0 if invalid.
decompress_scratch_size:
	do
		let qlog @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0

		t0 := qlog
		t0 <<= 32
		t0 >>= 32
		match t0
			when 15 then
				movi @res, 98304
			when 16 then
				movi @res, 163840
			when 17 then
				movi @res, 294912
			when 18 then
				movi @res, 557056
			when 19 then
				movi @res, 1081344
			when 20 then
				movi @res, 2129920
			else
				res = 0
		end
		ret
	end

// Overflow-free quantum count: ceil(uncompressed_size / (1 << qlog)), 0 if invalid qlog or size == 0.
num_quanta:
	do
		let usize_in @ abi.arg0, qlog_in @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 := qlog_in
		t0 <<= 32
		t0 >>= 32
		t1 := usize_in
		if t1 == 0 then
			res = 0
			ret
		end

		match t0
			when 15 then
				res := t1
				res >>= 15
				t1 &= 32767
				if t1 ~= 0 then
					res += 1
				end
			when 16 then
				res := t1
				res >>= 16
				t1 &= 65535
				if t1 ~= 0 then
					res += 1
				end
			when 17 then
				res := t1
				res >>= 17
				t1 &= 131071
				if t1 ~= 0 then
					res += 1
				end
			when 18 then
				res := t1
				res >>= 18
				t1 &= 262143
				if t1 ~= 0 then
					res += 1
				end
			when 19 then
				res := t1
				res >>= 19
				t1 &= 524287
				if t1 ~= 0 then
					res += 1
				end
			when 20 then
				res := t1
				res >>= 20
				t1 &= 1048575
				if t1 ~= 0 then
					res += 1
				end
			else
				res = 0
		end
		ret
	end

// Exact upper bound including 16B header, per-quantum 10B overhead (6B hdr + 4B CRC32C),
// 4B frame checksum, and seek table (4B * num_quanta + 8B trailer). Returns 0 on invalid qlog or overflow.
compress_bound:
	do
		let src_in @ abi.arg0, qlog_in @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let saved_src @ abi.s0

		t0 := qlog_in
		t0 <<= 32
		t0 >>= 32
		if t0 <u MIN_QLOG then
			res = 0
			ret
		end
		if t0 >u MAX_QLOG then
			res = 0
			ret
		end
		// Guard against addition overflow for absurdly huge inputs
		movi @t1, 0x7FFFFFFFFFFFFFFF
		if src_in >u t1 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, align 16
			saved_src := src_in
			invoke num_quanta
			// res = nq; per-quantum overhead = 10B (hdr+crc) + 4B (seek entry) = 14B
			t0 := res
			t0 <<= 3
			t1 := res
			t1 <<= 2
			t0 += t1
			t1 := res
			t1 <<= 1
			t0 += t1
			// Total = 16 (frame hdr) + 4 (frame checksum) + 8 (seek trailer) + src_len + 14 * nq
			res := saved_src
			res += t0
			res += 28
		end
		ret
	end

// Serialize validated FrameHeader into 16-byte little-endian wire header.
write_frame_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, hdr @ abi.s1, flg @ abi.s2, qlog @ abi.s3, uncomp @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end
		if a2 == 0 then
			res = 0
			ret
		end
		if a1 <u FRAME_HEADER_SIZE then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dst := a0
			hdr := a2

			t0 = mem8[hdr + FrameHeader.version]
			if t0 ~= VERSION then
				res = 0
				goto .wfh_done
			end

			flg = mem8[hdr + FrameHeader.flags]
			t0 := flg
			t0 &= 0xF0
			if t0 ~= 0 then
				res = 0
				goto .wfh_done
			end

			qlog = mem8[hdr + FrameHeader.quantum_log]
			if qlog <u MIN_QLOG then
				res = 0
				goto .wfh_done
			end
			if qlog >u MAX_QLOG then
				res = 0
				goto .wfh_done
			end

			uncomp = mem64[hdr + FrameHeader.uncompressed_size]
			t0 := flg
			t0 &= FLAG_SEEK_TABLE
			if t0 ~= 0 then
				a0 := uncomp
				a1 := qlog
				invoke num_quanta
				movi @t1, 0xFFFFFFFF
				if res >u t1 then
					res = 0
					goto .wfh_done
				end
			end

			movi @t0, MAGIC
			mem32[dst] = t0
			t0 = VERSION
			mem8[dst + 4] = t0
			mem8[dst + 5] = flg
			mem8[dst + 6] = qlog
			t0 = 0
			mem8[dst + 7] = t0
			mem64[dst + 8] = uncomp
			res = 1
			.wfh_done:
		end
		ret
	end

// Strictly parse and validate a 16-byte CRPH v1.0 frame header per spec section 2.1.
parse_frame_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, out_hdr @ abi.s1, flg @ abi.s2, qlog @ abi.s3, uncomp @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end
		if a2 == 0 then
			res = 0
			ret
		end
		if a1 <u FRAME_HEADER_SIZE then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := a0
			out_hdr := a2

			t0 = mem32[src]
			movi @t1, MAGIC
			if t0 ~= t1 then
				res = 0
				goto .pfh_done
			end

			t0 = mem8[src + 4]
			if t0 ~= VERSION then
				res = 0
				goto .pfh_done
			end

			flg = mem8[src + 5]
			t0 := flg
			t0 &= 0xF0
			if t0 ~= 0 then
				res = 0
				goto .pfh_done
			end

			qlog = mem8[src + 6]
			if qlog <u MIN_QLOG then
				res = 0
				goto .pfh_done
			end
			if qlog >u MAX_QLOG then
				res = 0
				goto .pfh_done
			end

			// Byte 7 is reserved and must be 0
			t0 = mem8[src + 7]
			if t0 ~= 0 then
				res = 0
				goto .pfh_done
			end

			uncomp = mem64[src + 8]
			t0 := flg
			t0 &= FLAG_SEEK_TABLE
			if t0 ~= 0 then
				a0 := uncomp
				a1 := qlog
				invoke num_quanta
				movi @t1, 0xFFFFFFFF
				if res >u t1 then
					res = 0
					goto .pfh_done
				end
			end

			mem64[out_hdr + FrameHeader.uncompressed_size] = uncomp
			mem8[out_hdr + FrameHeader.flags] = flg
			mem8[out_hdr + FrameHeader.quantum_log] = qlog
			t0 = VERSION
			mem8[out_hdr + FrameHeader.version] = t0
			t0 = 0
			mem8[out_hdr + 11] = t0
			mem32[out_hdr + 12] = t0
			res = 1
			.pfh_done:
		end
		ret
	end

// Validate and serialize a 6-byte quantum header per spec section 2.2.
write_quantum_header:
	do
		let dst @ abi.arg0, cap @ abi.arg1, qh @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let tier @ abi.arg1, fac @ abi.arg3

		if dst == 0 then
			res = 0
			ret
		end
		if qh == 0 then
			res = 0
			ret
		end
		if cap <u QUANTUM_HEADER_SIZE then
			res = 0
			ret
		end

		tier = mem8[qh + QuantumHeader.tier_id]
		if tier >u TIER_CRAB_HAMMER then
			res = 0
			ret
		end

		fac = mem8[qh + QuantumHeader.facade_id]
		if fac >u FACADE_BCN_16B then
			res = 0
			ret
		end

		t0 = mem8[qh + QuantumHeader.qflags]
		// Reserved bits 5..7 must be 0
		t1 := t0
		t1 &= 0xE0
		if t1 ~= 0 then
			res = 0
			ret
		end

		// Bits 1..3: LIT_CTX_MODE (CrabHammer: 0..5; all other tiers: must be 0)
		t1 := t0
		t1 >>= 1
		t1 &= 7
		if tier == TIER_CRAB_HAMMER then
			if t1 >u 5 then
				res = 0
				ret
			end
		else
			if t1 ~= 0 then
				res = 0
				ret
			end
		end

		// Tier-specific qflag/facade/comp_len invariants
		if tier <=u TIER_RLE then
			if fac ~= 0 then
				res = 0
				ret
			end
			t1 := t0
			t1 &= 0x0F
			if t1 ~= 0 then
				res = 0
				ret
			end
			if tier == TIER_RLE then
				t1 = mem32[qh + QuantumHeader.comp_len]
				if t1 ~= 1 then
					res = 0
					ret
				end
			end
		elseif tier <=u TIER_WATER_GUN then
			t1 := t0
			t1 &= QFLAG_SUB_LITERAL
			if t1 ~= 0 then
				res = 0
				ret
			end
		end

		// Emit 6-byte wire header
		t1 := tier
		t1 <<= 4
		t1 |= fac
		mem8[dst] = t1
		mem8[dst + 1] = t0
		t1 = mem32[qh + QuantumHeader.comp_len]
		mem32[dst + 2] = t1
		res = 1
		ret
	end

// Strictly parse and validate a 6-byte quantum header per spec section 2.2.
parse_quantum_header:
	do
		let src @ abi.arg0, slen @ abi.arg1, out_qh @ abi.arg2
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let tier @ abi.arg1, fac @ abi.arg3

		if src == 0 then
			res = 0
			ret
		end
		if out_qh == 0 then
			res = 0
			ret
		end
		if slen <u QUANTUM_HEADER_SIZE then
			res = 0
			ret
		end

		t1 = mem8[src]
		tier := t1
		tier >>= 4
		if tier >u TIER_CRAB_HAMMER then
			res = 0
			ret
		end

		fac := t1
		fac &= 0x0F
		if fac >u FACADE_BCN_16B then
			res = 0
			ret
		end

		t0 = mem8[src + 1]
		// Reserved bits 5..7 must be 0
		t1 := t0
		t1 &= 0xE0
		if t1 ~= 0 then
			res = 0
			ret
		end

		// Bits 1..3: LIT_CTX_MODE
		t1 := t0
		t1 >>= 1
		t1 &= 7
		if tier == TIER_CRAB_HAMMER then
			if t1 >u 5 then
				res = 0
				ret
			end
		else
			if t1 ~= 0 then
				res = 0
				ret
			end
		end

		if tier <=u TIER_RLE then
			if fac ~= 0 then
				res = 0
				ret
			end
			t1 := t0
			t1 &= 0x0F
			if t1 ~= 0 then
				res = 0
				ret
			end
			if tier == TIER_RLE then
				t1 = mem32[src + 2]
				if t1 ~= 1 then
					res = 0
					ret
				end
			end
		elseif tier <=u TIER_WATER_GUN then
			t1 := t0
			t1 &= QFLAG_SUB_LITERAL
			if t1 ~= 0 then
				res = 0
				ret
			end
		end

		mem8[out_qh + QuantumHeader.tier_id] = tier
		mem8[out_qh + QuantumHeader.facade_id] = fac
		mem8[out_qh + QuantumHeader.qflags] = t0
		t1 = 0
		mem8[out_qh + QuantumHeader._pad] = t1
		t1 = mem32[src + 2]
		mem32[out_qh + QuantumHeader.comp_len] = t1
		res = 1
		ret
	end

// Read SEEK footer and compute exact byte offset, wire length, and raw length of quantum q_idx.
seek_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, qidx @ abi.s2, out_info @ abi.s3, nq @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end
		if a3 == 0 then
			res = 0
			ret
		end
		// Minimum frame with seek table: 16B header + 8B seek trailer
		if a1 <u 24 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr_buf: u8[16], quanta_end: u64, tbl_base: u64, min_wlen: u64), align 16
			src := a0
			slen := a1
			qidx := a2
			qidx <<= 32
			qidx >>= 32
			out_info := a3

			// Parse and validate frame header
			a0 := src
			a1 := slen
			addr_stack @a2, frame.hdr_buf
			invoke parse_frame_header
			if res == 0 then
				goto .sq_fail
			end

			// Require FLAG_SEEK_TABLE
			addr_stack @t0, frame.hdr_buf
			t1 = mem8[t0 + FrameHeader.flags]
			t0 := t1
			t0 &= FLAG_SEEK_TABLE
			if t0 == 0 then
				goto .sq_fail
			end

			// Compute num_quanta
			addr_stack @t0, frame.hdr_buf
			a0 = mem64[t0 + FrameHeader.uncompressed_size]
			a1 = mem8[t0 + FrameHeader.quantum_log]
			invoke num_quanta
			nq := res
			if qidx >=u nq then
				goto .sq_fail
			end

			// Verify SEEK trailer magic and quantum count
			t0 := slen
			t0 -= 4
			t0 = mem32[src + t0]
			movi @t1, SEEK_MAGIC
			if t0 ~= t1 then
				goto .sq_fail
			end
			t0 := slen
			t0 -= 8
			t0 = mem32[src + t0]
			if t0 ~= nq then
				goto .sq_fail
			end

			// Compute seek_table_bytes = nq * 4 + 8 and optional 4B frame checksum
			t0 := nq
			t0 <<= 2
			t0 += SEEK_TRAILER_SIZE
			addr_stack @t1, frame.hdr_buf
			t1 = mem8[t1 + FrameHeader.flags]
			a0 := t1
			a0 &= FLAG_FRAME_CHECKSUM
			a1 = 0
			if a0 ~= 0 then
				a1 = FRAME_CHECKSUM_SIZE
			end

			// Check slen >= FRAME_HEADER_SIZE + checksum_bytes + seek_table_bytes
			a2 := t0
			a2 += a1
			a2 += FRAME_HEADER_SIZE
			if slen <u a2 then
				goto .sq_fail
			end

			// tbl_base = src + slen - seek_table_bytes
			a3 := slen
			a3 -= t0
			// quanta_end = slen - seek_table_bytes - checksum_bytes
			a2 := a3
			a2 -= a1
			mem64[stack + frame.quanta_end] = a2
			a3 += src
			mem64[stack + frame.tbl_base] = a3

			// Minimum quantum wire size: 6B header + optional 4B CRC32C
			t0 := t1
			t0 &= FLAG_QUANTUM_CRC
			a0 = QUANTUM_HEADER_SIZE
			if t0 ~= 0 then
				a0 += QUANTUM_CRC_SIZE
			end
			mem64[stack + frame.min_wlen] = a0

			// Sum quantum wire sizes for i = 0 .. qidx
			a0 = 0
			a1 = FRAME_HEADER_SIZE
			a2 = mem64[stack + frame.tbl_base]
			a3 = mem64[stack + frame.quanta_end]
			while a0 <=u qidx do
				t0 := a0
				t0 <<= 2
				t0 = mem32[a2 + t0]
				t1 = mem64[stack + frame.min_wlen]
				if t0 <u t1 then
					goto .sq_fail
				end
				// Overflow-safe check: t0 <= quanta_end - cur_off
				t1 := a3
				t1 -= a1
				if t0 >u t1 then
					goto .sq_fail
				end
				if a0 == qidx then
					// Found target quantum: a1 = offset, t0 = wire_len
					mem64[out_info + SeekInfo.quantum_offset] = a1
					mem32[out_info + SeekInfo.quantum_wire_len] = t0
					break
				end
				a1 += t0
				a0 += 1
			end

			// Compute exact raw_len = min(qsize, uncompressed_size - (qidx << qlog))
			addr_stack @t0, frame.hdr_buf
			a0 = mem64[t0 + FrameHeader.uncompressed_size]
			t1 = mem8[t0 + FrameHeader.quantum_log]
			match t1
				when 15 then
					a1 = 32768
					a2 := qidx
					a2 <<= 15
				when 16 then
					movi @a1, 65536
					a2 := qidx
					a2 <<= 16
				when 17 then
					movi @a1, 131072
					a2 := qidx
					a2 <<= 17
				when 18 then
					movi @a1, 262144
					a2 := qidx
					a2 <<= 18
				when 19 then
					movi @a1, 524288
					a2 := qidx
					a2 <<= 19
				when 20 then
					movi @a1, 1048576
					a2 := qidx
					a2 <<= 20
				else
					goto .sq_fail
			end
			a0 -= a2
			if a0 <u a1 then
				a1 := a0
			end
			mem32[out_info + SeekInfo.raw_len] = a1
			res = 1
			goto .sq_done
			.sq_fail:
			res = 0
			.sq_done:
		end
		ret
	end

end
