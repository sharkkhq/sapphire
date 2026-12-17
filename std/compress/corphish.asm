// std/compress/corphish.asm — Layer 1: Corphish (CRPH) v1.0 Unified Multi-Tier Compression Facade
// Dependencies: std/enc/{transforms,rans}, std/hash/{xxhash,crc32c}, std/compress/corphish/*
// Freestanding, zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe.
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
//
// Emit both `corphish.rodata` and `corphish.text` (automatically emits all internal dependencies).
// Regions: rodata, text

module_version 1, 0, 0

import "std/enc/transforms.asm" as xform
import "std/enc/rans.asm" as rans
import "std/hash/xxhash.asm" as xxh
import "std/hash/crc32c.asm" as crc32c
import "std/compress/corphish/format.asm" as fmt
import "std/compress/corphish/facade.asm" as fac
import "std/compress/corphish/entropy.asm" as ent
import "std/compress/corphish/aquajet.asm" as aj
import "std/compress/corphish/watergun.asm" as wg
import "std/compress/corphish/vicegrip.asm" as vg
import "std/compress/corphish/crabhammer.asm" as chm
import "std/compress/corphish/endeavor.asm" as endv

// ============================================================================
// Re-Exported Wire Format Constants
// ============================================================================

MAGIC               = fmt.MAGIC
SEEK_MAGIC          = fmt.SEEK_MAGIC
VERSION             = fmt.VERSION

MIN_QLOG            = fmt.MIN_QLOG
MAX_QLOG            = fmt.MAX_QLOG
DEFAULT_QLOG        = fmt.DEFAULT_QLOG
MAX_WINDOW          = fmt.MAX_WINDOW

FRAME_HEADER_SIZE   = fmt.FRAME_HEADER_SIZE
QUANTUM_HEADER_SIZE = fmt.QUANTUM_HEADER_SIZE
QUANTUM_CRC_SIZE    = fmt.QUANTUM_CRC_SIZE
FRAME_CHECKSUM_SIZE = fmt.FRAME_CHECKSUM_SIZE
SEEK_TRAILER_SIZE   = fmt.SEEK_TRAILER_SIZE

FLAG_FRAME_CHECKSUM = fmt.FLAG_FRAME_CHECKSUM
FLAG_SEEK_TABLE     = fmt.FLAG_SEEK_TABLE
FLAG_INDEPENDENT    = fmt.FLAG_INDEPENDENT
FLAG_QUANTUM_CRC    = fmt.FLAG_QUANTUM_CRC

QFLAG_SUB_LITERAL   = fmt.QFLAG_SUB_LITERAL
QFLAG_RESET_HISTORY = fmt.QFLAG_RESET_HISTORY

TIER_RAW            = fmt.TIER_RAW
TIER_RLE            = fmt.TIER_RLE
TIER_AQUA_JET       = fmt.TIER_AQUA_JET
TIER_WATER_GUN      = fmt.TIER_WATER_GUN
TIER_VICE_GRIP      = fmt.TIER_VICE_GRIP
TIER_CRAB_HAMMER    = fmt.TIER_CRAB_HAMMER
TIER_ENDEAVOR       = fmt.TIER_ENDEAVOR

FACADE_NONE         = fmt.FACADE_NONE
FACADE_DELTA1       = fmt.FACADE_DELTA1
FACADE_DELTA2       = fmt.FACADE_DELTA2
FACADE_DELTA4       = fmt.FACADE_DELTA4
FACADE_SHUFFLE2     = fmt.FACADE_SHUFFLE2
FACADE_SHUFFLE4     = fmt.FACADE_SHUFFLE4
FACADE_SHUFFLE8     = fmt.FACADE_SHUFFLE8
FACADE_BCJ_X86      = fmt.FACADE_BCJ_X86
FACADE_BCJ_A64      = fmt.FACADE_BCJ_A64
FACADE_BCN_8B       = fmt.FACADE_BCN_8B
FACADE_BCN_16B      = fmt.FACADE_BCN_16B
FACADE_AUTO         = endv.FACADE_AUTO

// ============================================================================
// Re-Exported Structs (layout=c)
// ============================================================================

struct FrameHeader, layout=c
	uncompressed_size: u64
	flags: u8
	quantum_log: u8
	version: u8
	_pad: u8[5]
end

assert FrameHeader.SIZE == fmt.FrameHeader.SIZE
assert FrameHeader.ALIGN == fmt.FrameHeader.ALIGN

struct QuantumHeader, layout=c
	tier_id: u8
	facade_id: u8
	qflags: u8
	_pad: u8
	comp_len: u32
end

assert QuantumHeader.SIZE == fmt.QuantumHeader.SIZE
assert QuantumHeader.ALIGN == fmt.QuantumHeader.ALIGN

struct SeekInfo, layout=c
	quantum_offset: u64
	quantum_wire_len: u32
	raw_len: u32
end

assert SeekInfo.SIZE == fmt.SeekInfo.SIZE
assert SeekInfo.ALIGN == fmt.SeekInfo.ALIGN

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

assert CorphishEncParams.SIZE == fmt.CorphishEncParams.SIZE
assert CorphishEncParams.ALIGN == fmt.CorphishEncParams.ALIGN

struct CorphishDecParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
end

assert CorphishDecParams.SIZE == fmt.CorphishDecParams.SIZE
assert CorphishDecParams.ALIGN == fmt.CorphishDecParams.ALIGN

// Internal descriptor for _decode_one_quantum
struct _DecQDesc, layout=c
	pay_ptr: ptr
	comp_len: usize
	dst_ptr: ptr
	raw_len: usize
	scratch: ptr
	scratch_len: usize
	hist_base: ptr
	hist_pos: usize
	rep3_ptr: ptr
	rep7_ptr: ptr
	tier_id: u32
	facade_id: u32
	qflags: u32
	start_ip: u32
end

assert _DecQDesc.SIZE == 96
assert _DecQDesc.ALIGN == 8

// ============================================================================
// Zero-Byte Re-Exported Function Aliases & Hydro FFI Surface
// ============================================================================

// hydro: function compress_bound(src_len: usize, qlog: u32): usize
alias compress_bound          = fmt.compress_bound

// hydro: function decompress_scratch_size(qlog: u32): usize
alias decompress_scratch_size = fmt.decompress_scratch_size

// hydro: function frame_info(src: *const u8, src_len: usize, out_hdr: *FrameHeader): bool
alias frame_info              = fmt.parse_frame_header

// hydro: function seek_quantum(src: *const u8, src_len: usize, q_idx: u32, out_info: *SeekInfo): bool
alias seek_quantum            = fmt.seek_quantum

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function enc_scratch_size(tier: u32, qlog: u32): usize
contract enc_scratch_size
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function compress(p: *const CorphishEncParams): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 2592
	stack_net 0
end

// hydro: function decompress(p: *const CorphishDecParams): (usize, bool)
contract decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1792
	stack_net 0
end

// hydro: function decompress_quantum(p: *const CorphishDecParams, q_idx: u32): (usize, bool)
contract decompress_quantum
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1792
	stack_net 0
end

// ============================================================================
// Private Helper Contracts
// ============================================================================

contract _qsize_from_qlog
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _fill_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _decode_one_quantum
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1408
	stack_net 0
end

// ============================================================================
// Read-Only Data Region
// ============================================================================

region rodata, align=16
	emit xxh.rodata
	emit crc32c.rodata
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16
	emit xform.text
	emit rans.text
	emit xxh.text
	emit crc32c.text
	emit fmt.text
	emit fac.text
	emit ent.text
	emit aj.text
	emit wg.text
	emit vg.text
	emit chm.text
	emit endv.text

// Maps qlog in 15..20 to (1 << qlog), or 0 if out of range.
_qsize_from_qlog:
	do
		let qlog_in @ abi.arg0, res @ abi.ret0, t0 @ abi.t0
		t0 := qlog_in
		t0 <<= 32
		t0 >>= 32
		match t0
			when 15 then
				movi @res, 32768
			when 16 then
				movi @res, 65536
			when 17 then
				movi @res, 131072
			when 18 then
				movi @res, 262144
			when 19 then
				movi @res, 524288
			when 20 then
				movi @res, 1048576
			else
				res = 0
		end
		ret
	end

// Fill dst[0..len) with byte val.
_fill_bytes:
	do
		let dst @ abi.arg0, len @ abi.arg1, val @ abi.arg2
		let i @ abi.t0
		i = 0
		while i <u len do
			mem8[dst + i] = val
			i += 1
		end
		ret
	end

// Returns required encoder scratch size for (tier, qlog).
// qlog == 0 defaults to DEFAULT_QLOG (17). Returns 0 on invalid tier/qlog or for RAW/RLE.
enc_scratch_size:
	do
		let tier_in @ abi.arg0, qlog_in @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0
		let tier @ abi.s0, qsize @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			tier := tier_in
			tier <<= 32
			tier >>= 32
			t0 := qlog_in
			t0 <<= 32
			t0 >>= 32
			if t0 == 0 then
				t0 = DEFAULT_QLOG
			end
			tier_in := t0
			invoke _qsize_from_qlog
			qsize := res
			if qsize == 0 then
				res = 0
				goto .ess_done
			end

			match tier
				when 0 then
					res = 0
				when 1 then
					res = 0
				when 2 then
					invoke aj.enc_scratch_size
					res += qsize
				when 3 then
					tier_in := qsize
					invoke wg.enc_scratch_size
					res += qsize
				when 4 then
					tier_in := qsize
					invoke vg.enc_scratch_size
					res += qsize
				when 5 then
					tier_in := qsize
					invoke chm.enc_scratch_size
					res += qsize
				when 6 then
					tier_in := qsize
					invoke endv.enc_scratch_size
				else
					res = 0
			end
			.ess_done:
		end
		ret
	end

// Decode a single validated quantum payload into desc.dst_ptr[0..desc.raw_len) and invert Facade.
// Returns 1 on success, 0 on failure.
_decode_one_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let d @ abi.s0, raw_len @ abi.s1, dst @ abi.s2, fid @ abi.s3, tid @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sub_p: u8[96]), align 16
			d := a0
			raw_len = mem64[d + _DecQDesc.raw_len]
			dst = mem64[d + _DecQDesc.dst_ptr]
			tid = mem32[d + _DecQDesc.tier_id]
			fid = mem32[d + _DecQDesc.facade_id]

			if raw_len == 0 then
				r0 = 1
				goto .doq_done
			end

			if tid == TIER_RAW then
				a0 := dst
				a1 = mem64[d + _DecQDesc.pay_ptr]
				a2 := raw_len
				invoke endv._copy_bytes
				r0 = 1
				goto .doq_done
			elseif tid == TIER_RLE then
				t0 = mem64[d + _DecQDesc.pay_ptr]
				a2 = mem8[t0]
				a0 := dst
				a1 := raw_len
				invoke _fill_bytes
				r0 = 1
				goto .doq_done
			elseif tid == TIER_AQUA_JET then
				addr_stack @a0, frame.sub_p
				t0 = mem64[d + _DecQDesc.pay_ptr]
				mem64[a0 + aj.AquaJetParams.src] = t0
				t0 = mem64[d + _DecQDesc.comp_len]
				mem64[a0 + aj.AquaJetParams.src_len] = t0
				mem64[a0 + aj.AquaJetParams.dst] = dst
				mem64[a0 + aj.AquaJetParams.dst_cap] = raw_len
				t0 = mem64[d + _DecQDesc.scratch]
				mem64[a0 + aj.AquaJetParams.scratch] = t0
				t0 = mem64[d + _DecQDesc.scratch_len]
				mem64[a0 + aj.AquaJetParams.scratch_len] = t0
				t0 = mem64[d + _DecQDesc.hist_base]
				mem64[a0 + aj.AquaJetParams.hist_base] = t0
				t0 = mem64[d + _DecQDesc.hist_pos]
				mem64[a0 + aj.AquaJetParams.hist_pos] = t0
				t0 = mem64[d + _DecQDesc.rep3_ptr]
				mem64[a0 + aj.AquaJetParams.rep_ptr] = t0
				invoke aj.decode_quantum
				if r1 == 0 then
					goto .doq_fail
				end
				if r0 ~= raw_len then
					goto .doq_fail
				end
			elseif tid == TIER_WATER_GUN then
				addr_stack @a0, frame.sub_p
				t0 = mem64[d + _DecQDesc.pay_ptr]
				mem64[a0 + wg.WaterGunParams.src] = t0
				t0 = mem64[d + _DecQDesc.comp_len]
				mem64[a0 + wg.WaterGunParams.src_len] = t0
				mem64[a0 + wg.WaterGunParams.dst] = dst
				mem64[a0 + wg.WaterGunParams.dst_cap] = raw_len
				t0 = mem64[d + _DecQDesc.scratch]
				mem64[a0 + wg.WaterGunParams.scratch] = t0
				t0 = mem64[d + _DecQDesc.scratch_len]
				mem64[a0 + wg.WaterGunParams.scratch_len] = t0
				t0 = mem64[d + _DecQDesc.hist_base]
				mem64[a0 + wg.WaterGunParams.hist_base] = t0
				t0 = mem64[d + _DecQDesc.hist_pos]
				mem64[a0 + wg.WaterGunParams.hist_pos] = t0
				t0 = mem64[d + _DecQDesc.rep3_ptr]
				mem64[a0 + wg.WaterGunParams.rep_ptr] = t0
				t0 = 0
				mem32[a0 + wg.WaterGunParams.effort] = t0
				mem32[a0 + wg.WaterGunParams._pad] = t0
				mem64[a0 + wg.WaterGunParams.qflags_out] = t0
				invoke wg.decode_quantum
				if r1 == 0 then
					goto .doq_fail
				end
				if r0 ~= raw_len then
					goto .doq_fail
				end
			elseif tid == TIER_VICE_GRIP then
				addr_stack @a0, frame.sub_p
				t0 = mem64[d + _DecQDesc.pay_ptr]
				mem64[a0 + vg.ViceGripParams.src] = t0
				t0 = mem64[d + _DecQDesc.comp_len]
				mem64[a0 + vg.ViceGripParams.src_len] = t0
				mem64[a0 + vg.ViceGripParams.dst] = dst
				mem64[a0 + vg.ViceGripParams.dst_cap] = raw_len
				t0 = mem64[d + _DecQDesc.scratch]
				mem64[a0 + vg.ViceGripParams.scratch] = t0
				t0 = mem64[d + _DecQDesc.scratch_len]
				mem64[a0 + vg.ViceGripParams.scratch_len] = t0
				t0 = mem64[d + _DecQDesc.hist_base]
				mem64[a0 + vg.ViceGripParams.hist_base] = t0
				t0 = mem64[d + _DecQDesc.hist_pos]
				mem64[a0 + vg.ViceGripParams.hist_pos] = t0
				t0 = mem64[d + _DecQDesc.rep3_ptr]
				mem64[a0 + vg.ViceGripParams.rep_ptr] = t0
				t0 = 0
				mem32[a0 + vg.ViceGripParams.effort] = t0
				t0 = mem32[d + _DecQDesc.qflags]
				mem32[a0 + vg.ViceGripParams.qflags] = t0
				t0 = 0
				mem64[a0 + vg.ViceGripParams.qflags_out] = t0
				invoke vg.decode_quantum
				if r1 == 0 then
					goto .doq_fail
				end
				if r0 ~= raw_len then
					goto .doq_fail
				end
			elseif tid == TIER_CRAB_HAMMER then
				addr_stack @a0, frame.sub_p
				t0 = mem64[d + _DecQDesc.pay_ptr]
				mem64[a0 + chm.CrabHammerParams.src] = t0
				t0 = mem64[d + _DecQDesc.comp_len]
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				mem64[a0 + chm.CrabHammerParams.dst] = dst
				mem64[a0 + chm.CrabHammerParams.dst_cap] = raw_len
				t0 = mem64[d + _DecQDesc.scratch]
				mem64[a0 + chm.CrabHammerParams.scratch] = t0
				t0 = mem64[d + _DecQDesc.scratch_len]
				mem64[a0 + chm.CrabHammerParams.scratch_len] = t0
				t0 = mem64[d + _DecQDesc.hist_base]
				mem64[a0 + chm.CrabHammerParams.hist_base] = t0
				t0 = mem64[d + _DecQDesc.hist_pos]
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
				t0 = mem64[d + _DecQDesc.rep7_ptr]
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = t0
				t0 = 0
				mem32[a0 + chm.CrabHammerParams.effort] = t0
				t0 = mem32[d + _DecQDesc.qflags]
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				t0 = 0
				mem64[a0 + chm.CrabHammerParams.qflags_out] = t0
				invoke chm.decode_quantum
				if r1 == 0 then
					goto .doq_fail
				end
				if r0 ~= raw_len then
					goto .doq_fail
				end
			else
				goto .doq_fail
			end

			// Invert Facade if active
			if fid ~= FACADE_NONE then
				// DELTA (1..3) and BCJ (7..8) support direct in-place decode;
				// SHUFFLE (4..6) and BCN (9..10) decode into reclaimed scratch then copy back.
				t0 = 0
				if fid >=u FACADE_SHUFFLE2 then
					if fid <=u FACADE_SHUFFLE8 then
						t0 = 1
					end
				end
				if fid >=u FACADE_BCN_8B then
					t0 = 1
				end

				addr_stack @a0, frame.sub_p
				mem64[a0 + fac.FacadeParams.src] = dst
				mem64[a0 + fac.FacadeParams.len] = raw_len
				if t0 ~= 0 then
					t1 = mem64[d + _DecQDesc.scratch]
					mem64[a0 + fac.FacadeParams.dst] = t1
				else
					mem64[a0 + fac.FacadeParams.dst] = dst
				end
				mem32[a0 + fac.FacadeParams.facade_id] = fid
				t1 = mem32[d + _DecQDesc.start_ip]
				mem32[a0 + fac.FacadeParams.start_ip] = t1
				// Save out-of-place flag in tid (no longer needed)
				tid := t0
				invoke fac.decode
				if r0 == 0 then
					goto .doq_fail
				end
				if tid ~= 0 then
					a0 := dst
					a1 = mem64[d + _DecQDesc.scratch]
					a2 := raw_len
					invoke endv._copy_bytes
				end
			end

			r0 = 1
			goto .doq_done

			.doq_fail:
			r0 = 0
			.doq_done:
		end
		ret
	end

// Compress a full CRPH v1.0 frame. Returns (comp_len, true) or (0, false).
compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, in_pos @ abi.s1, out_pos @ abi.s2, q_raw_len @ abi.s3, qsize @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, dst: u64, dcap: u64, scr: u64, scr_len: u64, tier: u64, effort: u64, flg: u64, qlog: u64, fmode: u64, lam: u64, nq: u64, hdr_off: u64, pay_off: u64, pay_cap: u64, q_src: u64, q_hb: u64, q_hp: u64, enc_src: u64, enc_hb: u64, enc_hp: u64, tier_scr: u64, tier_scr_len: u64, base_qf: u64, fh: u8[16], qh: u8[8], rep3: u32[3], rep7: u32[7], saved_rep3: u32[3], saved_rep7: u32[7], qf_tmp: u32, _pad0: u32, sub_p: u8[112]), align 16
			p := a0
			t0 = mem64[p + CorphishEncParams.src]
			mem64[stack + frame.src] = t0
			t1 = mem64[p + CorphishEncParams.src_len]
			mem64[stack + frame.slen] = t1
			if t1 ~= 0 then
				if t0 == 0 then
					goto .c_fail
				end
			end
			t0 = mem64[p + CorphishEncParams.dst]
			if t0 == 0 then
				goto .c_fail
			end
			mem64[stack + frame.dst] = t0
			t0 = mem64[p + CorphishEncParams.dst_cap]
			mem64[stack + frame.dcap] = t0
			t0 = mem64[p + CorphishEncParams.scratch]
			mem64[stack + frame.scr] = t0
			t0 = mem64[p + CorphishEncParams.scratch_len]
			mem64[stack + frame.scr_len] = t0

			t0 = mem32[p + CorphishEncParams.tier]
			if t0 >u TIER_ENDEAVOR then
				goto .c_fail
			end
			mem64[stack + frame.tier] = t0

			t0 = mem32[p + CorphishEncParams.effort]
			mem64[stack + frame.effort] = t0

			t0 = mem32[p + CorphishEncParams.flags]
			t1 := t0
			t1 &= 0xF0
			if t1 ~= 0 then
				goto .c_fail
			end
			if t0 >u 15 then
				goto .c_fail
			end
			mem64[stack + frame.flg] = t0

			t0 = mem32[p + CorphishEncParams.quantum_log]
			if t0 == 0 then
				t0 = DEFAULT_QLOG
			end
			if t0 <u MIN_QLOG then
				goto .c_fail
			end
			if t0 >u MAX_QLOG then
				goto .c_fail
			end
			mem64[stack + frame.qlog] = t0

			// Validate facade_mode
			t0 = mem32[p + CorphishEncParams.facade_mode]
			t1 = mem64[stack + frame.tier]
			if t1 == TIER_ENDEAVOR then
				if t0 >u FACADE_BCN_16B then
					if t0 ~= FACADE_AUTO then
						goto .c_fail
					end
				end
			elseif t1 <=u TIER_RLE then
				if t0 ~= FACADE_NONE then
					goto .c_fail
				end
			else
				if t0 >u FACADE_BCN_16B then
					goto .c_fail
				end
			end
			mem64[stack + frame.fmode] = t0

			t0 = mem32[p + CorphishEncParams.lambda]
			mem64[stack + frame.lam] = t0

			// Compute qsize & validate scratch
			a0 = mem64[stack + frame.qlog]
			invoke _qsize_from_qlog
			qsize := r0
			if qsize == 0 then
				goto .c_fail
			end

			a0 = mem64[stack + frame.tier]
			a1 = mem64[stack + frame.qlog]
			invoke enc_scratch_size
			if r0 ~= 0 then
				t0 = mem64[stack + frame.scr]
				if t0 == 0 then
					goto .c_fail
				end
				t1 = mem64[stack + frame.scr_len]
				if t1 <u r0 then
					goto .c_fail
				end
			end

			// Compute num_quanta
			a0 = mem64[stack + frame.slen]
			a1 = mem64[stack + frame.qlog]
			invoke fmt.num_quanta
			mem64[stack + frame.nq] = r0

			// Write 16-byte CRPH frame header
			addr_stack @a2, frame.fh
			t0 = mem64[stack + frame.slen]
			mem64[a2 + FrameHeader.uncompressed_size] = t0
			t0 = mem64[stack + frame.flg]
			mem8[a2 + FrameHeader.flags] = t0
			t0 = mem64[stack + frame.qlog]
			mem8[a2 + FrameHeader.quantum_log] = t0
			t0 = VERSION
			mem8[a2 + FrameHeader.version] = t0
			a0 = mem64[stack + frame.dst]
			a1 = mem64[stack + frame.dcap]
			invoke fmt.write_frame_header
			if r0 == 0 then
				goto .c_fail
			end

			out_pos = FRAME_HEADER_SIZE
			in_pos = 0

			// Initialize repeat offsets
			t0 = 1
			mem32[stack + frame.rep3] = t0
			mem32[stack + frame.rep7] = t0
			t0 = 4
			mem32[stack + frame.rep3 + 4] = t0
			mem32[stack + frame.rep7 + 4] = t0
			t0 = 8
			mem32[stack + frame.rep3 + 8] = t0
			mem32[stack + frame.rep7 + 8] = t0
			t0 = 12
			mem32[stack + frame.rep7 + 12] = t0
			t0 = 16
			mem32[stack + frame.rep7 + 16] = t0
			t0 = 24
			mem32[stack + frame.rep7 + 20] = t0
			t0 = 32
			mem32[stack + frame.rep7 + 24] = t0

			// Loop over all quanta
			t0 = 1
			while t0 ~= 0 do
				t1 = mem64[stack + frame.slen]
				if in_pos >=u t1 then
					break
				end
				q_raw_len := t1
				q_raw_len -= in_pos
				if q_raw_len >u qsize then
					q_raw_len := qsize
				end

				t0 = mem64[stack + frame.src]
				t0 += in_pos
				mem64[stack + frame.q_src] = t0

				mem64[stack + frame.hdr_off] = out_pos
				t0 := out_pos
				t0 += QUANTUM_HEADER_SIZE
				t1 = mem64[stack + frame.flg]
				t1 &= FLAG_QUANTUM_CRC
				if t1 ~= 0 then
					t0 += QUANTUM_CRC_SIZE
				end
				t1 = mem64[stack + frame.dcap]
				if t0 >u t1 then
					goto .c_fail
				end
				mem64[stack + frame.pay_off] = t0
				t1 -= t0
				mem64[stack + frame.pay_cap] = t1

				// Reset history if FLAG_INDEPENDENT
				t0 = mem64[stack + frame.flg]
				t0 &= FLAG_INDEPENDENT
				if t0 ~= 0 then
					t1 = 1
					mem32[stack + frame.rep3] = t1
					mem32[stack + frame.rep7] = t1
					t1 = 4
					mem32[stack + frame.rep3 + 4] = t1
					mem32[stack + frame.rep7 + 4] = t1
					t1 = 8
					mem32[stack + frame.rep3 + 8] = t1
					mem32[stack + frame.rep7 + 8] = t1
					t1 = 12
					mem32[stack + frame.rep7 + 12] = t1
					t1 = 16
					mem32[stack + frame.rep7 + 16] = t1
					t1 = 24
					mem32[stack + frame.rep7 + 20] = t1
					t1 = 32
					mem32[stack + frame.rep7 + 24] = t1
					t1 = mem64[stack + frame.q_src]
					mem64[stack + frame.q_hb] = t1
					t1 = 0
					mem64[stack + frame.q_hp] = t1
				else
					t1 = mem64[stack + frame.src]
					mem64[stack + frame.q_hb] = t1
					mem64[stack + frame.q_hp] = in_pos
				end

				t0 = mem64[stack + frame.tier]
				if t0 == TIER_RAW then
					goto .c_emit_raw
				elseif t0 == TIER_RLE then
					a0 = mem64[stack + frame.q_src]
					a1 := q_raw_len
					invoke endv._is_constant
					if r0 ~= 0 then
						goto .c_emit_rle
					end
					goto .c_emit_raw
				elseif t0 == TIER_ENDEAVOR then
					addr_stack @a0, frame.sub_p
					t1 = mem64[stack + frame.q_src]
					mem64[a0 + endv.EndeavorParams.src] = t1
					mem64[a0 + endv.EndeavorParams.src_len] = q_raw_len
					t1 = mem64[stack + frame.dst]
					a1 = mem64[stack + frame.pay_off]
					t1 += a1
					mem64[a0 + endv.EndeavorParams.dst] = t1
					t1 = mem64[stack + frame.pay_cap]
					mem64[a0 + endv.EndeavorParams.dst_cap] = t1
					t1 = mem64[stack + frame.scr]
					mem64[a0 + endv.EndeavorParams.scratch] = t1
					t1 = mem64[stack + frame.scr_len]
					mem64[a0 + endv.EndeavorParams.scratch_len] = t1
					t1 = mem64[stack + frame.q_hb]
					mem64[a0 + endv.EndeavorParams.hist_base] = t1
					t1 = mem64[stack + frame.q_hp]
					mem64[a0 + endv.EndeavorParams.hist_pos] = t1
					addr_stack @t1, frame.rep3
					mem64[a0 + endv.EndeavorParams.rep3_ptr] = t1
					addr_stack @t1, frame.rep7
					mem64[a0 + endv.EndeavorParams.rep7_ptr] = t1
					mem32[a0 + endv.EndeavorParams.start_ip] = in_pos
					t1 = mem64[stack + frame.effort]
					mem32[a0 + endv.EndeavorParams.effort] = t1
					t1 = mem64[stack + frame.lam]
					mem32[a0 + endv.EndeavorParams.lambda] = t1
					t1 = mem64[stack + frame.fmode]
					mem32[a0 + endv.EndeavorParams.facade_hint] = t1
					addr_stack @t1, frame.qh
					mem64[a0 + endv.EndeavorParams.out_qh] = t1
					invoke endv.encode_quantum
					if r1 == 0 then
						goto .c_fail
					end
					// If Endeavor chose a non-NONE facade (which sets RESET_HISTORY), reset rep caches
					t0 = mem8[stack + frame.qh + QuantumHeader.facade_id]
					if t0 ~= FACADE_NONE then
						t1 = 1
						mem32[stack + frame.rep3] = t1
						mem32[stack + frame.rep7] = t1
						t1 = 4
						mem32[stack + frame.rep3 + 4] = t1
						mem32[stack + frame.rep7 + 4] = t1
						t1 = 8
						mem32[stack + frame.rep3 + 8] = t1
						mem32[stack + frame.rep7 + 8] = t1
						t1 = 12
						mem32[stack + frame.rep7 + 12] = t1
						t1 = 16
						mem32[stack + frame.rep7 + 16] = t1
						t1 = 24
						mem32[stack + frame.rep7 + 20] = t1
						t1 = 32
						mem32[stack + frame.rep7 + 24] = t1
					end
					goto .c_write_qhdr
				end

				// Fixed tiers 2..5: first check constant quantum -> RLE
				if q_raw_len >=u 2 then
					a0 = mem64[stack + frame.q_src]
					a1 := q_raw_len
					invoke endv._is_constant
					if r0 ~= 0 then
						goto .c_emit_rle
					end
				end

				// Save rep caches in case we fall back to RAW
				t0 = mem32[stack + frame.rep3]
				mem32[stack + frame.saved_rep3] = t0
				t0 = mem32[stack + frame.rep3 + 4]
				mem32[stack + frame.saved_rep3 + 4] = t0
				t0 = mem32[stack + frame.rep3 + 8]
				mem32[stack + frame.saved_rep3 + 8] = t0
				a0 = 0
				while a0 <u 7 do
					a1 := a0
					a1 <<= 2
					addr_stack @t0, frame.rep7
					t1 = mem32[t0 + a1]
					addr_stack @t0, frame.saved_rep7
					mem32[t0 + a1] = t1
					a0 += 1
				end

				// Apply Facade if facade_mode != 0 (forces RESET_HISTORY per spec §1)
				t0 = mem64[stack + frame.fmode]
				if t0 ~= FACADE_NONE then
					addr_stack @a0, frame.sub_p
					t1 = mem64[stack + frame.q_src]
					mem64[a0 + fac.FacadeParams.src] = t1
					mem64[a0 + fac.FacadeParams.len] = q_raw_len
					t1 = mem64[stack + frame.scr]
					mem64[a0 + fac.FacadeParams.dst] = t1
					mem32[a0 + fac.FacadeParams.facade_id] = t0
					mem32[a0 + fac.FacadeParams.start_ip] = in_pos
					invoke fac.encode
					if r0 == 0 then
						goto .c_fail
					end
					t0 = mem64[stack + frame.scr]
					mem64[stack + frame.enc_src] = t0
					mem64[stack + frame.enc_hb] = t0
					t1 = 0
					mem64[stack + frame.enc_hp] = t1
					t0 += qsize
					mem64[stack + frame.tier_scr] = t0
					t1 = mem64[stack + frame.scr_len]
					t1 -= qsize
					mem64[stack + frame.tier_scr_len] = t1
					t0 = QFLAG_RESET_HISTORY
					mem64[stack + frame.base_qf] = t0
				else
					t0 = mem64[stack + frame.q_src]
					mem64[stack + frame.enc_src] = t0
					t0 = mem64[stack + frame.q_hb]
					mem64[stack + frame.enc_hb] = t0
					t0 = mem64[stack + frame.q_hp]
					mem64[stack + frame.enc_hp] = t0
					t0 = mem64[stack + frame.scr]
					mem64[stack + frame.tier_scr] = t0
					t0 = mem64[stack + frame.scr_len]
					mem64[stack + frame.tier_scr_len] = t0
					t0 = 0
					mem64[stack + frame.base_qf] = t0
				end

				t0 = 0
				mem32[stack + frame.qf_tmp] = t0

				t0 = mem64[stack + frame.tier]
				if t0 == TIER_AQUA_JET then
					addr_stack @a0, frame.sub_p
					t1 = mem64[stack + frame.enc_src]
					mem64[a0 + aj.AquaJetParams.src] = t1
					mem64[a0 + aj.AquaJetParams.src_len] = q_raw_len
					t1 = mem64[stack + frame.dst]
					a1 = mem64[stack + frame.pay_off]
					t1 += a1
					mem64[a0 + aj.AquaJetParams.dst] = t1
					t1 = mem64[stack + frame.pay_cap]
					mem64[a0 + aj.AquaJetParams.dst_cap] = t1
					t1 = mem64[stack + frame.tier_scr]
					mem64[a0 + aj.AquaJetParams.scratch] = t1
					t1 = mem64[stack + frame.tier_scr_len]
					mem64[a0 + aj.AquaJetParams.scratch_len] = t1
					t1 = mem64[stack + frame.enc_hb]
					mem64[a0 + aj.AquaJetParams.hist_base] = t1
					t1 = mem64[stack + frame.enc_hp]
					mem64[a0 + aj.AquaJetParams.hist_pos] = t1
					t1 = mem64[stack + frame.fmode]
					if t1 == FACADE_NONE then
						addr_stack @t1, frame.rep3
					else
						t1 = 0
					end
					mem64[a0 + aj.AquaJetParams.rep_ptr] = t1
					invoke aj.encode_quantum
				elseif t0 == TIER_WATER_GUN then
					addr_stack @a0, frame.sub_p
					t1 = mem64[stack + frame.enc_src]
					mem64[a0 + wg.WaterGunParams.src] = t1
					mem64[a0 + wg.WaterGunParams.src_len] = q_raw_len
					t1 = mem64[stack + frame.dst]
					a1 = mem64[stack + frame.pay_off]
					t1 += a1
					mem64[a0 + wg.WaterGunParams.dst] = t1
					t1 = mem64[stack + frame.pay_cap]
					mem64[a0 + wg.WaterGunParams.dst_cap] = t1
					t1 = mem64[stack + frame.tier_scr]
					mem64[a0 + wg.WaterGunParams.scratch] = t1
					t1 = mem64[stack + frame.tier_scr_len]
					mem64[a0 + wg.WaterGunParams.scratch_len] = t1
					t1 = mem64[stack + frame.enc_hb]
					mem64[a0 + wg.WaterGunParams.hist_base] = t1
					t1 = mem64[stack + frame.enc_hp]
					mem64[a0 + wg.WaterGunParams.hist_pos] = t1
					t1 = mem64[stack + frame.fmode]
					if t1 == FACADE_NONE then
						addr_stack @t1, frame.rep3
					else
						t1 = 0
					end
					mem64[a0 + wg.WaterGunParams.rep_ptr] = t1
					t1 = mem64[stack + frame.effort]
					mem32[a0 + wg.WaterGunParams.effort] = t1
					t1 = 0
					mem32[a0 + wg.WaterGunParams._pad] = t1
					addr_stack @t1, frame.qf_tmp
					mem64[a0 + wg.WaterGunParams.qflags_out] = t1
					invoke wg.encode_quantum
				elseif t0 == TIER_VICE_GRIP then
					addr_stack @a0, frame.sub_p
					t1 = mem64[stack + frame.enc_src]
					mem64[a0 + vg.ViceGripParams.src] = t1
					mem64[a0 + vg.ViceGripParams.src_len] = q_raw_len
					t1 = mem64[stack + frame.dst]
					a1 = mem64[stack + frame.pay_off]
					t1 += a1
					mem64[a0 + vg.ViceGripParams.dst] = t1
					t1 = mem64[stack + frame.pay_cap]
					mem64[a0 + vg.ViceGripParams.dst_cap] = t1
					t1 = mem64[stack + frame.tier_scr]
					mem64[a0 + vg.ViceGripParams.scratch] = t1
					t1 = mem64[stack + frame.tier_scr_len]
					mem64[a0 + vg.ViceGripParams.scratch_len] = t1
					t1 = mem64[stack + frame.enc_hb]
					mem64[a0 + vg.ViceGripParams.hist_base] = t1
					t1 = mem64[stack + frame.enc_hp]
					mem64[a0 + vg.ViceGripParams.hist_pos] = t1
					t1 = mem64[stack + frame.fmode]
					if t1 == FACADE_NONE then
						addr_stack @t1, frame.rep3
					else
						t1 = 0
					end
					mem64[a0 + vg.ViceGripParams.rep_ptr] = t1
					t1 = mem64[stack + frame.effort]
					mem32[a0 + vg.ViceGripParams.effort] = t1
					t1 = 0
					mem32[a0 + vg.ViceGripParams.qflags] = t1
					addr_stack @t1, frame.qf_tmp
					mem64[a0 + vg.ViceGripParams.qflags_out] = t1
					invoke vg.encode_quantum
				else
					// TIER_CRAB_HAMMER
					addr_stack @a0, frame.sub_p
					t1 = mem64[stack + frame.enc_src]
					mem64[a0 + chm.CrabHammerParams.src] = t1
					mem64[a0 + chm.CrabHammerParams.src_len] = q_raw_len
					t1 = mem64[stack + frame.dst]
					a1 = mem64[stack + frame.pay_off]
					t1 += a1
					mem64[a0 + chm.CrabHammerParams.dst] = t1
					t1 = mem64[stack + frame.pay_cap]
					mem64[a0 + chm.CrabHammerParams.dst_cap] = t1
					t1 = mem64[stack + frame.tier_scr]
					mem64[a0 + chm.CrabHammerParams.scratch] = t1
					t1 = mem64[stack + frame.tier_scr_len]
					mem64[a0 + chm.CrabHammerParams.scratch_len] = t1
					t1 = mem64[stack + frame.enc_hb]
					mem64[a0 + chm.CrabHammerParams.hist_base] = t1
					t1 = mem64[stack + frame.enc_hp]
					mem64[a0 + chm.CrabHammerParams.hist_pos] = t1
					t1 = mem64[stack + frame.fmode]
					if t1 == FACADE_NONE then
						addr_stack @t1, frame.rep7
					else
						t1 = 0
					end
					mem64[a0 + chm.CrabHammerParams.rep_ptr] = t1
					t1 = mem64[stack + frame.effort]
					mem32[a0 + chm.CrabHammerParams.effort] = t1
					t1 = 0
					mem32[a0 + chm.CrabHammerParams.qflags] = t1
					addr_stack @t1, frame.qf_tmp
					mem64[a0 + chm.CrabHammerParams.qflags_out] = t1
					invoke chm.encode_quantum
				end

				// Check if compressed payload strictly beats raw
				if r1 ~= 0 then
					if r0 <u q_raw_len then
						mem32[stack + frame.qh + QuantumHeader.comp_len] = r0
						t0 = mem64[stack + frame.tier]
						mem8[stack + frame.qh + QuantumHeader.tier_id] = t0
						t1 = mem64[stack + frame.fmode]
						mem8[stack + frame.qh + QuantumHeader.facade_id] = t1
						t1 = mem32[stack + frame.qf_tmp]
						t1 &= 15
						a0 = mem64[stack + frame.base_qf]
						t1 |= a0
						mem8[stack + frame.qh + QuantumHeader.qflags] = t1
						t1 = 0
						mem8[stack + frame.qh + QuantumHeader._pad] = t1
						// If facade != NONE, reset rep caches to stay in lockstep with decoder
						t1 = mem64[stack + frame.fmode]
						if t1 ~= FACADE_NONE then
							t0 = 1
							mem32[stack + frame.rep3] = t0
							mem32[stack + frame.rep7] = t0
							t0 = 4
							mem32[stack + frame.rep3 + 4] = t0
							mem32[stack + frame.rep7 + 4] = t0
							t0 = 8
							mem32[stack + frame.rep3 + 8] = t0
							mem32[stack + frame.rep7 + 8] = t0
							t0 = 12
							mem32[stack + frame.rep7 + 12] = t0
							t0 = 16
							mem32[stack + frame.rep7 + 16] = t0
							t0 = 24
							mem32[stack + frame.rep7 + 20] = t0
							t0 = 32
							mem32[stack + frame.rep7 + 24] = t0
						end
						goto .c_write_qhdr
					end
				end

				// Restore rep caches before RAW fallback
				t0 = mem32[stack + frame.saved_rep3]
				mem32[stack + frame.rep3] = t0
				t0 = mem32[stack + frame.saved_rep3 + 4]
				mem32[stack + frame.rep3 + 4] = t0
				t0 = mem32[stack + frame.saved_rep3 + 8]
				mem32[stack + frame.rep3 + 8] = t0
				a0 = 0
				while a0 <u 7 do
					a1 := a0
					a1 <<= 2
					addr_stack @t0, frame.saved_rep7
					t1 = mem32[t0 + a1]
					addr_stack @t0, frame.rep7
					mem32[t0 + a1] = t1
					a0 += 1
				end

				.c_emit_raw:
				t0 = mem64[stack + frame.pay_cap]
				if q_raw_len >u t0 then
					goto .c_fail
				end
				a0 = mem64[stack + frame.dst]
				t0 = mem64[stack + frame.pay_off]
				a0 += t0
				a1 = mem64[stack + frame.q_src]
				a2 := q_raw_len
				invoke endv._copy_bytes
				t0 = TIER_RAW
				mem8[stack + frame.qh + QuantumHeader.tier_id] = t0
				t0 = FACADE_NONE
				mem8[stack + frame.qh + QuantumHeader.facade_id] = t0
				mem8[stack + frame.qh + QuantumHeader.qflags] = t0
				mem8[stack + frame.qh + QuantumHeader._pad] = t0
				mem32[stack + frame.qh + QuantumHeader.comp_len] = q_raw_len
				goto .c_write_qhdr

				.c_emit_rle:
				t0 = mem64[stack + frame.pay_cap]
				if t0 <u 1 then
					goto .c_fail
				end
				t0 = mem64[stack + frame.q_src]
				t1 = mem8[t0]
				t0 = mem64[stack + frame.dst]
				a0 = mem64[stack + frame.pay_off]
				mem8[t0 + a0] = t1
				t0 = TIER_RLE
				mem8[stack + frame.qh + QuantumHeader.tier_id] = t0
				t0 = FACADE_NONE
				mem8[stack + frame.qh + QuantumHeader.facade_id] = t0
				mem8[stack + frame.qh + QuantumHeader.qflags] = t0
				mem8[stack + frame.qh + QuantumHeader._pad] = t0
				t0 = 1
				mem32[stack + frame.qh + QuantumHeader.comp_len] = t0

				.c_write_qhdr:
				a0 = mem64[stack + frame.dst]
				t0 = mem64[stack + frame.hdr_off]
				a0 += t0
				a1 = QUANTUM_HEADER_SIZE
				addr_stack @a2, frame.qh
				invoke fmt.write_quantum_header
				if r0 == 0 then
					goto .c_fail
				end

				// Optional per-quantum CRC32C over qheader[0..6] || payload[0..comp_len]
				t0 = mem64[stack + frame.flg]
				t0 &= FLAG_QUANTUM_CRC
				if t0 ~= 0 then
					a0 = 0
					a1 = mem64[stack + frame.dst]
					t1 = mem64[stack + frame.hdr_off]
					a1 += t1
					a2 = QUANTUM_HEADER_SIZE
					invoke crc32c.update
					a0 := r0
					a1 = mem64[stack + frame.dst]
					t1 = mem64[stack + frame.pay_off]
					a1 += t1
					a2 = mem32[stack + frame.qh + QuantumHeader.comp_len]
					invoke crc32c.update
					t0 = mem64[stack + frame.dst]
					t1 = mem64[stack + frame.hdr_off]
					t1 += QUANTUM_HEADER_SIZE
					mem32[t0 + t1] = r0
				end

				t0 = mem32[stack + frame.qh + QuantumHeader.comp_len]
				out_pos = mem64[stack + frame.pay_off]
				out_pos += t0
				in_pos += q_raw_len
				t0 = 1
			end

			// Optional 4-byte XXH3-64 low-32 frame checksum
			t0 = mem64[stack + frame.flg]
			t0 &= FLAG_FRAME_CHECKSUM
			if t0 ~= 0 then
				t1 := out_pos
				t1 += FRAME_CHECKSUM_SIZE
				a0 = mem64[stack + frame.dcap]
				if t1 >u a0 then
					goto .c_fail
				end
				a0 = mem64[stack + frame.src]
				a1 = mem64[stack + frame.slen]
				invoke xxh.xxh3_64
				t0 = mem64[stack + frame.dst]
				mem32[t0 + out_pos] = r0
				out_pos += FRAME_CHECKSUM_SIZE
			end

			// Optional SEEK table footer (walk quanta headers directly in dst — zero extra scratch!)
			t0 = mem64[stack + frame.flg]
			t0 &= FLAG_SEEK_TABLE
			if t0 ~= 0 then
				t0 = mem64[stack + frame.nq]
				t1 := t0
				t1 <<= 2
				t1 += SEEK_TRAILER_SIZE
				t1 += out_pos
				a0 = mem64[stack + frame.dcap]
				if t1 >u a0 then
					goto .c_fail
				end

				// Fixed per-quantum header+crc size
				q_raw_len = QUANTUM_HEADER_SIZE
				t0 = mem64[stack + frame.flg]
				t0 &= FLAG_QUANTUM_CRC
				if t0 ~= 0 then
					q_raw_len += QUANTUM_CRC_SIZE
				end

				// Walk written quanta starting at offset 16
				in_pos = FRAME_HEADER_SIZE
				a0 = 0
				a1 = mem64[stack + frame.nq]
				a2 = mem64[stack + frame.dst]
				while a0 <u a1 do
					t0 := in_pos
					t0 += 2
					t1 = mem32[a2 + t0]
					t1 += q_raw_len
					mem32[a2 + out_pos] = t1
					out_pos += 4
					in_pos += t1
					a0 += 1
				end

				mem32[a2 + out_pos] = a1
				out_pos += 4
				movi @t0, SEEK_MAGIC
				mem32[a2 + out_pos] = t0
				out_pos += 4
			end

			r0 := out_pos
			r1 = 1
			goto .c_done

			.c_fail:
			r0 = 0
			r1 = 0
			.c_done:
		end
		ret
	end

// Decompress a full CRPH v1.0 frame. Returns (uncompressed_size, true) or (0, false).
decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, in_pos @ abi.s1, out_pos @ abi.s2, q_raw_len @ abi.s3, qsize @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, dst: u64, dcap: u64, scr: u64, scr_len: u64, uncomp: u64, flg: u64, qlog: u64, nq: u64, pay_off: u64, clen: u64, quanta_end: u64, fh: u8[16], qh: u8[8], rep3: u32[3], rep7: u32[7], desc: u8[96]), align 16
			p := a0
			t0 = mem64[p + CorphishDecParams.src]
			if t0 == 0 then
				goto .d_fail
			end
			mem64[stack + frame.src] = t0
			t0 = mem64[p + CorphishDecParams.src_len]
			mem64[stack + frame.slen] = t0
			t0 = mem64[p + CorphishDecParams.dst]
			mem64[stack + frame.dst] = t0
			t0 = mem64[p + CorphishDecParams.dst_cap]
			mem64[stack + frame.dcap] = t0
			t0 = mem64[p + CorphishDecParams.scratch]
			mem64[stack + frame.scr] = t0
			t0 = mem64[p + CorphishDecParams.scratch_len]
			mem64[stack + frame.scr_len] = t0

			// Parse & strictly validate 16-byte frame header
			a0 = mem64[stack + frame.src]
			a1 = mem64[stack + frame.slen]
			addr_stack @a2, frame.fh
			invoke fmt.parse_frame_header
			if r0 == 0 then
				goto .d_fail
			end

			t0 = mem64[stack + frame.fh + FrameHeader.uncompressed_size]
			mem64[stack + frame.uncomp] = t0
			t1 = mem64[stack + frame.dcap]
			if t0 >u t1 then
				goto .d_fail
			end
			if t0 ~= 0 then
				t1 = mem64[stack + frame.dst]
				if t1 == 0 then
					goto .d_fail
				end
			end

			t0 = mem8[stack + frame.fh + FrameHeader.flags]
			mem64[stack + frame.flg] = t0
			t0 = mem8[stack + frame.fh + FrameHeader.quantum_log]
			mem64[stack + frame.qlog] = t0

			// Validate scratch_len >= decompress_scratch_size(qlog)
			a0 := t0
			invoke fmt.decompress_scratch_size
			if r0 == 0 then
				goto .d_fail
			end
			t0 = mem64[stack + frame.scr]
			if t0 == 0 then
				goto .d_fail
			end
			t1 = mem64[stack + frame.scr_len]
			if t1 <u r0 then
				goto .d_fail
			end

			a0 = mem64[stack + frame.qlog]
			invoke _qsize_from_qlog
			qsize := r0
			if qsize == 0 then
				goto .d_fail
			end

			a0 = mem64[stack + frame.uncomp]
			a1 = mem64[stack + frame.qlog]
			invoke fmt.num_quanta
			mem64[stack + frame.nq] = r0

			// Initialize repeat offsets
			t0 = 1
			mem32[stack + frame.rep3] = t0
			mem32[stack + frame.rep7] = t0
			t0 = 4
			mem32[stack + frame.rep3 + 4] = t0
			mem32[stack + frame.rep7 + 4] = t0
			t0 = 8
			mem32[stack + frame.rep3 + 8] = t0
			mem32[stack + frame.rep7 + 8] = t0
			t0 = 12
			mem32[stack + frame.rep7 + 12] = t0
			t0 = 16
			mem32[stack + frame.rep7 + 16] = t0
			t0 = 24
			mem32[stack + frame.rep7 + 20] = t0
			t0 = 32
			mem32[stack + frame.rep7 + 24] = t0

			in_pos = FRAME_HEADER_SIZE
			out_pos = 0

			// Loop over all quanta
			t0 = 1
			while t0 ~= 0 do
				t1 = mem64[stack + frame.uncomp]
				if out_pos >=u t1 then
					break
				end
				q_raw_len := t1
				q_raw_len -= out_pos
				if q_raw_len >u qsize then
					q_raw_len := qsize
				end

				// Parse 6-byte quantum header
				t0 = mem64[stack + frame.slen]
				if in_pos >u t0 then
					goto .d_fail
				end
				a1 := t0
				a1 -= in_pos
				a0 = mem64[stack + frame.src]
				a0 += in_pos
				addr_stack @a2, frame.qh
				invoke fmt.parse_quantum_header
				if r0 == 0 then
					goto .d_fail
				end

				// Enforce spec §2.2 invariant: facade_id != 0 => (INDEPENDENT || RESET_HISTORY)
				t0 = mem8[stack + frame.qh + QuantumHeader.facade_id]
				if t0 ~= FACADE_NONE then
					t1 = mem64[stack + frame.flg]
					t1 &= FLAG_INDEPENDENT
					if t1 == 0 then
						t1 = mem8[stack + frame.qh + QuantumHeader.qflags]
						t1 &= QFLAG_RESET_HISTORY
						if t1 == 0 then
							goto .d_fail
						end
					end
				end

				// Validate comp_len bounds
				t0 = mem32[stack + frame.qh + QuantumHeader.comp_len]
				mem64[stack + frame.clen] = t0
				t1 = mem8[stack + frame.qh + QuantumHeader.tier_id]
				if t1 == TIER_RAW then
					if t0 ~= q_raw_len then
						goto .d_fail
					end
				elseif t1 == TIER_RLE then
					if t0 ~= 1 then
						goto .d_fail
					end
				else
					a0 := qsize
					a0 += 64
					if t0 >u a0 then
						goto .d_fail
					end
				end

				// Compute payload offset & check bounds
				t0 := in_pos
				t0 += QUANTUM_HEADER_SIZE
				t1 = mem64[stack + frame.flg]
				t1 &= FLAG_QUANTUM_CRC
				if t1 ~= 0 then
					t0 += QUANTUM_CRC_SIZE
				end
				mem64[stack + frame.pay_off] = t0
				t1 = mem64[stack + frame.clen]
				t0 += t1
				a0 = mem64[stack + frame.slen]
				if t0 >u a0 then
					goto .d_fail
				end

				// Verify optional per-quantum CRC32C
				t0 = mem64[stack + frame.flg]
				t0 &= FLAG_QUANTUM_CRC
				if t0 ~= 0 then
					a0 = 0
					a1 = mem64[stack + frame.src]
					a1 += in_pos
					a2 = QUANTUM_HEADER_SIZE
					invoke crc32c.update
					a0 := r0
					a1 = mem64[stack + frame.src]
					t1 = mem64[stack + frame.pay_off]
					a1 += t1
					a2 = mem64[stack + frame.clen]
					invoke crc32c.update
					t0 = mem64[stack + frame.src]
					t1 := in_pos
					t1 += QUANTUM_HEADER_SIZE
					t0 = mem32[t0 + t1]
					if r0 ~= t0 then
						goto .d_fail
					end
				end

				// Check if history resets for this quantum
				t0 = mem64[stack + frame.flg]
				t0 &= FLAG_INDEPENDENT
				t1 = mem8[stack + frame.qh + QuantumHeader.qflags]
				t1 &= QFLAG_RESET_HISTORY
				t0 |= t1
				if t0 ~= 0 then
					t1 = 1
					mem32[stack + frame.rep3] = t1
					mem32[stack + frame.rep7] = t1
					t1 = 4
					mem32[stack + frame.rep3 + 4] = t1
					mem32[stack + frame.rep7 + 4] = t1
					t1 = 8
					mem32[stack + frame.rep3 + 8] = t1
					mem32[stack + frame.rep7 + 8] = t1
					t1 = 12
					mem32[stack + frame.rep7 + 12] = t1
					t1 = 16
					mem32[stack + frame.rep7 + 16] = t1
					t1 = 24
					mem32[stack + frame.rep7 + 20] = t1
					t1 = 32
					mem32[stack + frame.rep7 + 24] = t1
				end

				// Fill _DecQDesc and decode quantum
				addr_stack @a0, frame.desc
				t1 = mem64[stack + frame.src]
				a1 = mem64[stack + frame.pay_off]
				t1 += a1
				mem64[a0 + _DecQDesc.pay_ptr] = t1
				t1 = mem64[stack + frame.clen]
				mem64[a0 + _DecQDesc.comp_len] = t1
				t1 = mem64[stack + frame.dst]
				t1 += out_pos
				mem64[a0 + _DecQDesc.dst_ptr] = t1
				mem64[a0 + _DecQDesc.raw_len] = q_raw_len
				t1 = mem64[stack + frame.scr]
				mem64[a0 + _DecQDesc.scratch] = t1
				t1 = mem64[stack + frame.scr_len]
				mem64[a0 + _DecQDesc.scratch_len] = t1
				if t0 ~= 0 then
					t1 = mem64[stack + frame.dst]
					t1 += out_pos
					mem64[a0 + _DecQDesc.hist_base] = t1
					t1 = 0
					mem64[a0 + _DecQDesc.hist_pos] = t1
				else
					t1 = mem64[stack + frame.dst]
					mem64[a0 + _DecQDesc.hist_base] = t1
					mem64[a0 + _DecQDesc.hist_pos] = out_pos
				end
				t1 = mem8[stack + frame.qh + QuantumHeader.facade_id]
				if t1 ~= FACADE_NONE then
					t1 = 0
					mem64[a0 + _DecQDesc.rep3_ptr] = t1
					mem64[a0 + _DecQDesc.rep7_ptr] = t1
				else
					addr_stack @t1, frame.rep3
					mem64[a0 + _DecQDesc.rep3_ptr] = t1
					addr_stack @t1, frame.rep7
					mem64[a0 + _DecQDesc.rep7_ptr] = t1
				end
				t1 = mem8[stack + frame.qh + QuantumHeader.tier_id]
				mem32[a0 + _DecQDesc.tier_id] = t1
				t1 = mem8[stack + frame.qh + QuantumHeader.facade_id]
				mem32[a0 + _DecQDesc.facade_id] = t1
				t1 = mem8[stack + frame.qh + QuantumHeader.qflags]
				mem32[a0 + _DecQDesc.qflags] = t1
				mem32[a0 + _DecQDesc.start_ip] = out_pos
				invoke _decode_one_quantum
				if r0 == 0 then
					goto .d_fail
				end

				in_pos = mem64[stack + frame.pay_off]
				t0 = mem64[stack + frame.clen]
				in_pos += t0
				out_pos += q_raw_len
				t0 = 1
			end

			mem64[stack + frame.quanta_end] = in_pos

			// Verify optional 4-byte XXH3-64 frame checksum
			t0 = mem64[stack + frame.flg]
			t0 &= FLAG_FRAME_CHECKSUM
			if t0 ~= 0 then
				t1 := in_pos
				t1 += FRAME_CHECKSUM_SIZE
				a0 = mem64[stack + frame.slen]
				if t1 >u a0 then
					goto .d_fail
				end
				a0 = mem64[stack + frame.dst]
				a1 = mem64[stack + frame.uncomp]
				invoke xxh.xxh3_64
				t0 = mem64[stack + frame.src]
				t1 = mem32[t0 + in_pos]
				r0 <<= 32
				r0 >>= 32
				if r0 ~= t1 then
					goto .d_fail
				end
				in_pos += FRAME_CHECKSUM_SIZE
			end

			// Validate optional SEEK table footer
			t0 = mem64[stack + frame.flg]
			t0 &= FLAG_SEEK_TABLE
			if t0 ~= 0 then
				t0 = mem64[stack + frame.nq]
				t1 := t0
				t1 <<= 2
				a0 := in_pos
				a0 += t1
				a1 := a0
				a1 += SEEK_TRAILER_SIZE
				a2 = mem64[stack + frame.slen]
				if a1 ~= a2 then
					goto .d_fail
				end
				a2 = mem64[stack + frame.src]
				t1 = mem32[a2 + a0]
				if t1 ~= t0 then
					goto .d_fail
				end
				a0 += 4
				t1 = mem32[a2 + a0]
				movi @t0, SEEK_MAGIC
				if t1 ~= t0 then
					goto .d_fail
				end
				in_pos := a1
			end

			// Enforce exact consumption of entire input frame
			t0 = mem64[stack + frame.slen]
			if in_pos ~= t0 then
				goto .d_fail
			end

			r0 = mem64[stack + frame.uncomp]
			r1 = 1
			goto .d_done

			.d_fail:
			r0 = 0
			r1 = 0
			.d_done:
		end
		ret
	end

// O(1) random-access single-quantum decompressor via SEEK table.
// Requires FLAG_INDEPENDENT, q_idx == 0, or QFLAG_RESET_HISTORY on the target quantum.
decompress_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, qidx @ abi.s1, qoff @ abi.s2, qsize @ abi.s3, pay_off @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, dst: u64, dcap: u64, scr: u64, scr_len: u64, flg: u64, qlog: u64, raw_len: u64, clen: u64, fh: u8[16], sinfo: u8[16], qh: u8[8], desc: u8[96]), align 16
			p := a0
			qidx := a1
			qidx <<= 32
			qidx >>= 32

			t0 = mem64[p + CorphishDecParams.src]
			if t0 == 0 then
				goto .dq_fail
			end
			mem64[stack + frame.src] = t0
			t0 = mem64[p + CorphishDecParams.src_len]
			mem64[stack + frame.slen] = t0
			t0 = mem64[p + CorphishDecParams.dst]
			mem64[stack + frame.dst] = t0
			t0 = mem64[p + CorphishDecParams.dst_cap]
			mem64[stack + frame.dcap] = t0
			t0 = mem64[p + CorphishDecParams.scratch]
			mem64[stack + frame.scr] = t0
			t0 = mem64[p + CorphishDecParams.scratch_len]
			mem64[stack + frame.scr_len] = t0

			// Parse frame header
			a0 = mem64[stack + frame.src]
			a1 = mem64[stack + frame.slen]
			addr_stack @a2, frame.fh
			invoke fmt.parse_frame_header
			if r0 == 0 then
				goto .dq_fail
			end

			t0 = mem8[stack + frame.fh + FrameHeader.flags]
			mem64[stack + frame.flg] = t0
			t0 = mem8[stack + frame.fh + FrameHeader.quantum_log]
			mem64[stack + frame.qlog] = t0

			// Validate scratch_len >= decompress_scratch_size(qlog)
			a0 := t0
			invoke fmt.decompress_scratch_size
			if r0 == 0 then
				goto .dq_fail
			end
			t0 = mem64[stack + frame.scr]
			if t0 == 0 then
				goto .dq_fail
			end
			t1 = mem64[stack + frame.scr_len]
			if t1 <u r0 then
				goto .dq_fail
			end

			a0 = mem64[stack + frame.qlog]
			invoke _qsize_from_qlog
			qsize := r0
			if qsize == 0 then
				goto .dq_fail
			end

			// O(1) seek via SEEK table
			a0 = mem64[stack + frame.src]
			a1 = mem64[stack + frame.slen]
			a2 := qidx
			addr_stack @a3, frame.sinfo
			invoke fmt.seek_quantum
			if r0 == 0 then
				goto .dq_fail
			end

			qoff = mem64[stack + frame.sinfo + SeekInfo.quantum_offset]
			t0 = mem32[stack + frame.sinfo + SeekInfo.raw_len]
			mem64[stack + frame.raw_len] = t0
			t1 = mem64[stack + frame.dcap]
			if t0 >u t1 then
				goto .dq_fail
			end
			if t0 ~= 0 then
				t1 = mem64[stack + frame.dst]
				if t1 == 0 then
					goto .dq_fail
				end
			end

			// Parse quantum header at qoff
			a0 = mem64[stack + frame.src]
			a0 += qoff
			a1 = mem32[stack + frame.sinfo + SeekInfo.quantum_wire_len]
			addr_stack @a2, frame.qh
			invoke fmt.parse_quantum_header
			if r0 == 0 then
				goto .dq_fail
			end

			// Require FLAG_INDEPENDENT || q_idx == 0 || QFLAG_RESET_HISTORY
			// And per spec §2.2: facade_id != 0 ALWAYS requires FLAG_INDEPENDENT || QFLAG_RESET_HISTORY
			t0 = mem64[stack + frame.flg]
			t0 &= FLAG_INDEPENDENT
			if t0 == 0 then
				t1 = mem8[stack + frame.qh + QuantumHeader.qflags]
				t1 &= QFLAG_RESET_HISTORY
				if qidx ~= 0 then
					if t1 == 0 then
						goto .dq_fail
					end
				else
					t0 = mem8[stack + frame.qh + QuantumHeader.facade_id]
					if t0 ~= 0 then
						if t1 == 0 then
							goto .dq_fail
						end
					end
				end
			end

			// Validate wire length matches header + optional crc + comp_len
			t0 = mem32[stack + frame.qh + QuantumHeader.comp_len]
			mem64[stack + frame.clen] = t0
			pay_off := qoff
			pay_off += QUANTUM_HEADER_SIZE
			t1 = mem64[stack + frame.flg]
			t1 &= FLAG_QUANTUM_CRC
			if t1 ~= 0 then
				pay_off += QUANTUM_CRC_SIZE
			end
			t1 := pay_off
			t1 -= qoff
			t1 += t0
			a0 = mem32[stack + frame.sinfo + SeekInfo.quantum_wire_len]
			if t1 ~= a0 then
				goto .dq_fail
			end

			// Validate comp_len bounds
			t1 = mem8[stack + frame.qh + QuantumHeader.tier_id]
			if t1 == TIER_RAW then
				a0 = mem64[stack + frame.raw_len]
				if t0 ~= a0 then
					goto .dq_fail
				end
			elseif t1 == TIER_RLE then
				if t0 ~= 1 then
					goto .dq_fail
				end
			else
				a0 := qsize
				a0 += 64
				if t0 >u a0 then
					goto .dq_fail
				end
			end

			// Verify optional per-quantum CRC32C
			t0 = mem64[stack + frame.flg]
			t0 &= FLAG_QUANTUM_CRC
			if t0 ~= 0 then
				a0 = 0
				a1 = mem64[stack + frame.src]
				a1 += qoff
				a2 = QUANTUM_HEADER_SIZE
				invoke crc32c.update
				a0 := r0
				a1 = mem64[stack + frame.src]
				a1 += pay_off
				a2 = mem64[stack + frame.clen]
				invoke crc32c.update
				t0 = mem64[stack + frame.src]
				t1 := qoff
				t1 += QUANTUM_HEADER_SIZE
				t0 = mem32[t0 + t1]
				if r0 ~= t0 then
					goto .dq_fail
				end
			end

			// Decode single quantum with quantum-local history
			addr_stack @a0, frame.desc
			t0 = mem64[stack + frame.src]
			t0 += pay_off
			mem64[a0 + _DecQDesc.pay_ptr] = t0
			t0 = mem64[stack + frame.clen]
			mem64[a0 + _DecQDesc.comp_len] = t0
			t0 = mem64[stack + frame.dst]
			mem64[a0 + _DecQDesc.dst_ptr] = t0
			t1 = mem64[stack + frame.raw_len]
			mem64[a0 + _DecQDesc.raw_len] = t1
			t1 = mem64[stack + frame.scr]
			mem64[a0 + _DecQDesc.scratch] = t1
			t1 = mem64[stack + frame.scr_len]
			mem64[a0 + _DecQDesc.scratch_len] = t1
			mem64[a0 + _DecQDesc.hist_base] = t0
			t0 = 0
			mem64[a0 + _DecQDesc.hist_pos] = t0
			mem64[a0 + _DecQDesc.rep3_ptr] = t0
			mem64[a0 + _DecQDesc.rep7_ptr] = t0
			t0 = mem8[stack + frame.qh + QuantumHeader.tier_id]
			mem32[a0 + _DecQDesc.tier_id] = t0
			t0 = mem8[stack + frame.qh + QuantumHeader.facade_id]
			mem32[a0 + _DecQDesc.facade_id] = t0
			t0 = mem8[stack + frame.qh + QuantumHeader.qflags]
			mem32[a0 + _DecQDesc.qflags] = t0
			t0 := qidx
			t0 *= qsize
			mem32[a0 + _DecQDesc.start_ip] = t0
			invoke _decode_one_quantum
			if r0 == 0 then
				goto .dq_fail
			end

			r0 = mem64[stack + frame.raw_len]
			r1 = 1
			goto .dq_done

			.dq_fail:
			r0 = 0
			r1 = 0
			.dq_done:
		end
		ret
	end

end
