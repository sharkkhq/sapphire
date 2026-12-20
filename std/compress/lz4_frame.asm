// std/compress/lz4_frame.asm — Layer 1: LZ4 Frame Format v1.6.4 & LZ4-HC Block Compressor (6-ABI Portable)
// Dependencies: std/compress/lz4.asm, std/hash/xxhash.asm (freestanding, caller-owned scratch, zero global state)
// Regions: text

module_version 1, 0, 0

import "std/compress/lz4.asm" as lz4
import "std/hash/xxhash.asm" as xxh

LZ4F_MAGIC              = 0x184D2204
LZ4F_SKIP_MAGIC_MIN     = 0x184D2A50
LZ4F_SKIP_MAGIC_MAX     = 0x184D2A5F

LZ4F_FLAG_VERSION       = 0x40
LZ4F_FLAG_B_INDEP       = 0x20
LZ4F_FLAG_B_CHECKSUM    = 0x10
LZ4F_FLAG_C_SIZE        = 0x08
LZ4F_FLAG_C_CHECKSUM    = 0x04
LZ4F_FLAG_DICT_ID       = 0x01

LZ4F_ENC_BLOCK_CHECKSUM   = 1
LZ4F_ENC_CONTENT_CHECKSUM = 2
LZ4F_ENC_CONTENT_SIZE     = 4

enum Lz4fBlkId
	BLK_64K = 4
	BLK_256K
	BLK_1M
	BLK_4M
end

LZ4HC_HASH_SIZE         = 4096
LZ4HC_HASH_BYTES        = 16384
LZ4HC_CHAIN_BYTES       = 131072
LZ4HC_SCRATCH_BYTES     = 147456

LZ4HC_MIN_MATCH         = 4
LZ4HC_LAST_LITS         = 5
LZ4HC_MFLIMIT           = 12

// ---- LZ4-HC Block Compression Descriptor (48 bytes) ----
struct Lz4HcParams, layout=c
	src:     u64
	src_len: u64
	dst:     u64
	dst_cap: u64
	scratch: u64
	level:   u32
	_pad:    u32
end
assert Lz4HcParams.src == 0
assert Lz4HcParams.src_len == 8
assert Lz4HcParams.dst == 16
assert Lz4HcParams.dst_cap == 24
assert Lz4HcParams.scratch == 32
assert Lz4HcParams.level == 40
assert Lz4HcParams.SIZE == 48

// ---- LZ4 Frame Encoder Descriptor (56 bytes) ----
struct Lz4FrameEncParams, layout=c
	src:         u64
	src_len:     u64
	dst:         u64
	dst_cap:     u64
	scratch:     u64
	scratch_len: u64
	flags:       u32
	level:       u32
end
assert Lz4FrameEncParams.src == 0
assert Lz4FrameEncParams.src_len == 8
assert Lz4FrameEncParams.dst == 16
assert Lz4FrameEncParams.dst_cap == 24
assert Lz4FrameEncParams.scratch == 32
assert Lz4FrameEncParams.scratch_len == 40
assert Lz4FrameEncParams.flags == 48
assert Lz4FrameEncParams.level == 52
assert Lz4FrameEncParams.SIZE == 56

// ---- LZ4 Frame Decoder Descriptor (40 bytes) ----
struct Lz4FrameDecParams, layout=c
	src:     u64
	src_len: u64
	dst:     u64
	dst_cap: u64
	out_len: u64
end
assert Lz4FrameDecParams.src == 0
assert Lz4FrameDecParams.src_len == 8
assert Lz4FrameDecParams.dst == 16
assert Lz4FrameDecParams.dst_cap == 24
assert Lz4FrameDecParams.out_len == 32
assert Lz4FrameDecParams.SIZE == 40

// Internal HC search state (48 bytes)
struct _Lz4HcState, layout=c
	src:            u64
	scratch:        u64
	match_limit:    u64
	next_to_update: u64
	max_attempts:   u64
	pos:            u64
end
assert _Lz4HcState.SIZE == 48

// Internal dependent-block decode descriptor (40 bytes)
struct _Lz4DepDec, layout=c
	src:      u64
	src_len:  u64
	dst_base: u64
	dst_cur:  u64
	dst_end:  u64
end
assert _Lz4DepDec.SIZE == 40

// hydro: function hc_scratch_size(): usize
contract hc_scratch_size
	inputs    none
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function frame_compress_scratch(level: u32): usize
contract frame_compress_scratch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function frame_compress_bound(src_len: usize): usize
contract frame_compress_bound
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function hc_compress(p: *const Lz4HcParams): (usize, bool)
contract hc_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function frame_compress(p: *const Lz4FrameEncParams): (usize, bool)
contract frame_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function frame_decompress(p: *const Lz4FrameDecParams): (usize, bool)
contract frame_decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _hc_find_best
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _decompress_dep
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region text, align=16

hc_scratch_size:
	do
		let r0 @ abi.ret0
		movi @r0, LZ4HC_SCRATCH_BYTES
		ret
	end

frame_compress_scratch:
	do
		let lvl @ abi.arg0, r0 @ abi.ret0
		if lvl:32 >=u 2 then
			movi @r0, LZ4HC_SCRATCH_BYTES
		else
			movi @r0, lz4.LZ4_SCRATCH_BYTES
		end
		ret
	end

frame_compress_bound:
	do
		let src_len @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp = src_len
		tmp >>= 8
		res := src_len
		res += tmp
		res += 64
		ret
	end

// _hc_find_best(st: *_Lz4HcState) -> (best_len, best_off)
_hc_find_best:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_st @ abi.s0, s_src @ abi.s1, s_scr @ abi.s2, s_pos @ abi.s3, s_cur @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(best_len: u64, best_off: u64, attempts: u64, mlimit: u64, chain_base: u64), align 16
			s_st = a0
			s_src = mem64[s_st + _Lz4HcState.src]
			s_scr = mem64[s_st + _Lz4HcState.scratch]
			s_pos = mem64[s_st + _Lz4HcState.pos]
			t0 = mem64[s_st + _Lz4HcState.match_limit]
			mem64[stack + frame.mlimit] = t0
			t0 = s_scr
			movi @t1, LZ4HC_HASH_BYTES
			t0 += t1
			mem64[stack + frame.chain_base] = t0

			// Insert positions [next_to_update .. s_pos] into hash & chain tables
			s_cur = mem64[s_st + _Lz4HcState.next_to_update]
			while s_cur <=u s_pos do
				a0 = mem32[s_src + s_cur]
				movi @t1, 0x9e3779b1
				a0:32 *= t1:32
				a0:32 >>= 20
				a1 = mem32[s_scr + a0 * 4]
				a2 = 0
				if a1 ~= 0 then
					a1 -= 1
					if s_cur >u a1 then
						t0 = s_cur
						t0 -= a1
						t1 = t0
						t1 >>= 16
						if t1 == 0 then
							a2 = t0
						end
					end
				end
				t0 = s_cur
				t0 &= 0xffff
				t1 = mem64[stack + frame.chain_base]
				mem16[t1 + t0 * 2] = a2:32
				t0 = s_cur
				t0 += 1
				mem32[s_scr + a0 * 4] = t0:32
				s_cur += 1
			end
			mem64[s_st + _Lz4HcState.next_to_update] = s_cur

			// Walk hash chain starting from s_pos
			t0 = 0
			mem64[stack + frame.best_len] = t0
			mem64[stack + frame.best_off] = t0
			t0 = mem64[s_st + _Lz4HcState.max_attempts]
			mem64[stack + frame.attempts] = t0

			s_cur = s_pos
			.fb_loop:
			t0 = mem64[stack + frame.attempts]
			if t0 == 0 then
				goto .fb_done
			end
			t0 -= 1
			mem64[stack + frame.attempts] = t0

			t0 = s_cur
			t0 &= 0xffff
			t1 = mem64[stack + frame.chain_base]
			a0 = mem16[t1 + t0 * 2]
			if a0 == 0 then
				goto .fb_done
			end
			if s_cur <u a0 then
				goto .fb_done
			end
			s_cur -= a0
			a1 = s_pos
			a1 -= s_cur
			t0 = a1
			t0 >>= 16
			if t0 ~= 0 then
				goto .fb_done
			end

			// Quick 4-byte prefix check
			t0 = mem32[s_src + s_pos]
			t1 = mem32[s_src + s_cur]
			if t0:32 ~= t1:32 then
				goto .fb_loop
			end

			// Extend match length from 4 up to match_limit
			a3 = LZ4HC_MIN_MATCH
			a0 = mem64[stack + frame.mlimit]
			a0 -= s_pos
			a0 -= LZ4HC_MIN_MATCH
			a2 = s_src
			a2 += s_pos
			a2 += LZ4HC_MIN_MATCH
			a1 = s_src
			a1 += s_cur
			a1 += LZ4HC_MIN_MATCH

			while a0 >=u 8 do
				t0 = mem64[a2]
				t1 = mem64[a1]
				if t0 ~= t1 then
					t0 ~= t1
					if_arch aarch64
						rbit @t0, @t0
						clz @t0, @t0
					elseif_arch x86_64
						bsf @t0, @t0
					end
					t0 >>= 3
					a3 += t0
					goto .fb_cmp_best
				end
				a2 += 8
				a1 += 8
				a3 += 8
				a0 -= 8
			end
			while a0 ~= 0 do
				t0 = mem8[a2]
				t1 = mem8[a1]
				if t0 ~= t1 then
					goto .fb_cmp_best
				end
				a2 += 1
				a1 += 1
				a3 += 1
				a0 -= 1
			end

			.fb_cmp_best:
			t0 = mem64[stack + frame.best_len]
			if a3 >u t0 then
				mem64[stack + frame.best_len] = a3
				t1 = s_pos
				t1 -= s_cur
				mem64[stack + frame.best_off] = t1
				t0 = s_pos
				t0 += a3
				t1 = mem64[stack + frame.mlimit]
				if t0 >=u t1 then
					goto .fb_done
				end
			end
			goto .fb_loop

			.fb_done:
			r0 = mem64[stack + frame.best_len]
			r1 = mem64[stack + frame.best_off]
		end
		ret
	end

// hc_compress(p: *const Lz4HcParams) -> (out_len, ok)
hc_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_ip @ abi.s1, s_op @ abi.s2, s_mflimit @ abi.s3, s_anchor @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u8[48], src_len: u64, dst_base: u64, dst_end: u64, best_len: u64, best_off: u64, scratch: u64), align 16
			if a0 == 0 then
				goto .hc_err
			end
			a1 = mem64[a0 + Lz4HcParams.scratch]
			if a1 == 0 then
				goto .hc_err
			end
			mem64[stack + frame.scratch] = a1

			a2 = mem64[a0 + Lz4HcParams.src_len]
			if a2 == 0 then
				r0 = 0
				r1 = 1
				goto .hc_ret
			end
			t0 = a2
			t0 >>= 32
			if t0 ~= 0 then
				goto .hc_err
			end
			mem64[stack + frame.src_len] = a2

			s_src = mem64[a0 + Lz4HcParams.src]
			s_op = mem64[a0 + Lz4HcParams.dst]
			a3 = mem64[a0 + Lz4HcParams.dst_cap]
			if s_src == 0 then
				goto .hc_err
			end
			if s_op == 0 then
				goto .hc_err
			end
			t0 = s_op
			t0 += a3
			if t0 <u s_op then
				goto .hc_err
			end
			mem64[stack + frame.dst_base] = s_op
			mem64[stack + frame.dst_end] = t0

			// Compute max_attempts from level (clamped 1..12)
			t0 = mem32[a0 + Lz4HcParams.level]
			if t0 <u 1 then
				t0 = 1
			end
			if t0 >u 12 then
				t0 = 12
			end
			t1 = 8
			t1 *= t0
			if t0 >=u 9 then
				t1 = 128
			end
			if t0 >=u 11 then
				t1 = 256
			end

			// Initialize _Lz4HcState on stack
			addr_stack @a0, frame.st
			mem64[a0 + _Lz4HcState.src] = s_src
			mem64[a0 + _Lz4HcState.scratch] = a1
			mem64[a0 + _Lz4HcState.max_attempts] = t1
			t0 = 0
			mem64[a0 + _Lz4HcState.next_to_update] = t0

			// Zero hash table (16384 bytes = 2048 qwords)
			t1 = 2048
			a3 = a1
			while t1 ~= 0 do
				mem64[a3] = t0
				a3 += 8
				t1 -= 1
			end

			s_anchor = 0
			a2 = mem64[stack + frame.src_len]
			if a2 <u LZ4HC_MFLIMIT then
				goto .hc_last_lits
			end

			t0 = a2
			t0 -= LZ4HC_LAST_LITS
			mem64[a0 + _Lz4HcState.match_limit] = t0
			s_mflimit = a2
			s_mflimit -= LZ4HC_MFLIMIT
			s_ip = 0

			.hc_loop:
			if s_ip >u s_mflimit then
				goto .hc_last_lits
			end

			addr_stack @a0, frame.st
			mem64[a0 + _Lz4HcState.pos] = s_ip
			invoke _hc_find_best
			if r0 <u LZ4HC_MIN_MATCH then
				s_ip += 1
				goto .hc_loop
			end

			mem64[stack + frame.best_len] = r0
			mem64[stack + frame.best_off] = r1

			// Lazy match parsing: check if ip + 1 yields a strictly longer match
			.hc_lazy:
			t0 = s_ip
			t0 += 1
			if t0 >u s_mflimit then
				goto .hc_emit
			end
			addr_stack @a0, frame.st
			mem64[a0 + _Lz4HcState.pos] = t0
			invoke _hc_find_best
			t1 = mem64[stack + frame.best_len]
			if r0 >u t1 then
				s_ip += 1
				mem64[stack + frame.best_len] = r0
				mem64[stack + frame.best_off] = r1
				goto .hc_lazy
			end

			.hc_emit:
			// Emit sequence: literals [s_anchor .. s_ip), match (best_off, best_len)
			a0 = s_ip
			a0 -= s_anchor

			t0 = mem64[stack + frame.dst_end]
			if s_op >=u t0 then
				goto .hc_err
			end
			t1 = s_op
			s_op += 1

			if a0 <u 15 then
				t0 = a0
				t0 <<= 4
				mem8[t1] = t0:32
			else
				t0 = 0xf0
				mem8[t1] = t0:32
				a1 = a0
				a1 -= 15
				while a1 >=u 255 do
					t0 = mem64[stack + frame.dst_end]
					if s_op >=u t0 then
						goto .hc_err
					end
					t0 = 255
					mem8[s_op] = t0:32
					s_op += 1
					a1 -= 255
				end
				t0 = mem64[stack + frame.dst_end]
				if s_op >=u t0 then
					goto .hc_err
				end
				mem8[s_op] = a1:32
				s_op += 1
			end

			// Copy literal bytes
			t0 = mem64[stack + frame.dst_end]
			t0 -= s_op
			if a0 >u t0 then
				goto .hc_err
			end
			if a0 ~= 0 then
				a2 = s_src
				a2 += s_anchor
				a1 = a0
				while a1 >=u 8 do
					t0 = mem64[a2]
					mem64[s_op] = t0
					a2 += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[a2]
					mem8[s_op] = t0:32
					a2 += 1
					s_op += 1
					a1 -= 1
				end
			end

			// Emit 2-byte LE offset
			t0 = mem64[stack + frame.dst_end]
			t0 -= s_op
			if t0 <u 2 then
				goto .hc_err
			end
			a3 = mem64[stack + frame.best_off]
			mem16[s_op] = a3:32
			s_op += 2

			// Emit match length low nibble + extension bytes
			a3 = mem64[stack + frame.best_len]
			a1 = a3
			a1 -= LZ4HC_MIN_MATCH
			if a1 <u 15 then
				t0 = mem8[t1]
				t0 |= a1
				mem8[t1] = t0:32
			else
				t0 = mem8[t1]
				t0 |= 0x0f
				mem8[t1] = t0:32
				a1 -= 15
				while a1 >=u 255 do
					t0 = mem64[stack + frame.dst_end]
					if s_op >=u t0 then
						goto .hc_err
					end
					t0 = 255
					mem8[s_op] = t0:32
					s_op += 1
					a1 -= 255
				end
				t0 = mem64[stack + frame.dst_end]
				if s_op >=u t0 then
					goto .hc_err
				end
				mem8[s_op] = a1:32
				s_op += 1
			end

			s_ip += a3
			s_anchor = s_ip
			goto .hc_loop

			.hc_last_lits:
			a0 = mem64[stack + frame.src_len]
			a0 -= s_anchor

			t0 = mem64[stack + frame.dst_end]
			if s_op >=u t0 then
				goto .hc_err
			end
			if a0 <u 15 then
				t0 = a0
				t0 <<= 4
				mem8[s_op] = t0:32
				s_op += 1
			else
				t0 = 0xf0
				mem8[s_op] = t0:32
				s_op += 1
				a1 = a0
				a1 -= 15
				while a1 >=u 255 do
					t0 = mem64[stack + frame.dst_end]
					if s_op >=u t0 then
						goto .hc_err
					end
					t0 = 255
					mem8[s_op] = t0:32
					s_op += 1
					a1 -= 255
				end
				t0 = mem64[stack + frame.dst_end]
				if s_op >=u t0 then
					goto .hc_err
				end
				mem8[s_op] = a1:32
				s_op += 1
			end

			t0 = mem64[stack + frame.dst_end]
			t0 -= s_op
			if a0 >u t0 then
				goto .hc_err
			end
			if a0 ~= 0 then
				a2 = s_src
				a2 += s_anchor
				a1 = a0
				while a1 >=u 8 do
					t0 = mem64[a2]
					mem64[s_op] = t0
					a2 += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[a2]
					mem8[s_op] = t0:32
					a2 += 1
					s_op += 1
					a1 -= 1
				end
			end

			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .hc_ret

			.hc_err:
			r0 = 0
			r1 = 0
			.hc_ret:
		end
		ret
	end

// _decompress_dep(d: *_Lz4DepDec) -> (decoded_block_len, ok)
// Decompresses a dependent LZ4 block where match offsets may reference bytes back to dst_base.
_decompress_dep:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_base @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tok: u64, start_op: u64), align 16
			s_ip = mem64[a0 + _Lz4DepDec.src]
			a1 = mem64[a0 + _Lz4DepDec.src_len]
			s_base = mem64[a0 + _Lz4DepDec.dst_base]
			s_op = mem64[a0 + _Lz4DepDec.dst_cur]
			s_oend = mem64[a0 + _Lz4DepDec.dst_end]
			mem64[stack + frame.start_op] = s_op

			if a1 == 0 then
				r0 = 0
				r1 = 1
				goto .dd_ret
			end
			s_iend = s_ip
			s_iend += a1
			if s_iend <u s_ip then
				goto .dd_err
			end

			.dd_loop:
			if s_ip >=u s_iend then
				goto .dd_done
			end

			t0 = mem8[s_ip]
			mem64[stack + frame.tok] = t0
			s_ip += 1

			a0 = t0
			a0 >>= 4
			if a0 == 15 then
				repeat
					if s_ip >=u s_iend then
						goto .dd_err
					end
					a1 = mem8[s_ip]
					s_ip += 1
					a0 += a1
				until a1 ~= 255
			end

			t0 = s_iend
			t0 -= s_ip
			if a0 >u t0 then
				goto .dd_err
			end
			t0 = s_oend
			t0 -= s_op
			if a0 >u t0 then
				goto .dd_err
			end

			while a0 >=u 8 do
				t0 = mem64[s_ip]
				mem64[s_op] = t0
				s_ip += 8
				s_op += 8
				a0 -= 8
			end
			while a0 ~= 0 do
				t0 = mem8[s_ip]
				mem8[s_op] = t0:32
				s_ip += 1
				s_op += 1
				a0 -= 1
			end

			if s_ip >=u s_iend then
				goto .dd_done
			end

			t0 = s_iend
			t0 -= s_ip
			if t0 <u 2 then
				goto .dd_err
			end
			a2 = mem16[s_ip]
			s_ip += 2
			if a2 == 0 then
				goto .dd_err
			end
			t0 = s_op
			t0 -= s_base
			if a2 >u t0 then
				goto .dd_err
			end

			a0 = mem64[stack + frame.tok]
			a0 &= 0x0f
			if a0 == 15 then
				repeat
					if s_ip >=u s_iend then
						goto .dd_err
					end
					a1 = mem8[s_ip]
					s_ip += 1
					a0 += a1
				until a1 ~= 255
			end
			a0 += LZ4HC_MIN_MATCH

			t0 = s_oend
			t0 -= s_op
			if a0 >u t0 then
				goto .dd_err
			end

			a3 = s_op
			a3 -= a2
			if a2 >=u 8 then
				while a0 >=u 8 do
					t0 = mem64[a3]
					mem64[s_op] = t0
					a3 += 8
					s_op += 8
					a0 -= 8
				end
			end
			while a0 ~= 0 do
				t0 = mem8[a3]
				mem8[s_op] = t0:32
				a3 += 1
				s_op += 1
				a0 -= 1
			end
			goto .dd_loop

			.dd_done:
			r0 = s_op
			t0 = mem64[stack + frame.start_op]
			r0 -= t0
			r1 = 1
			goto .dd_ret

			.dd_err:
			r0 = 0
			r1 = 0
			.dd_ret:
		end
		ret
	end

// frame_compress(p: *const Lz4FrameEncParams) -> (out_len, ok)
frame_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_rem @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_flags @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_save: u64, dst_base: u64, blk_max: u64, level: u64, scratch: u64, hdr_start: u64, c_src: u64, c_len: u64, cfg: u8[48]), align 16
			if a0 == 0 then
				goto .fe_err
			end
			mem64[stack + frame.p_save] = a0
			s_src = mem64[a0 + Lz4FrameEncParams.src]
			s_rem = mem64[a0 + Lz4FrameEncParams.src_len]
			s_op = mem64[a0 + Lz4FrameEncParams.dst]
			a1 = mem64[a0 + Lz4FrameEncParams.dst_cap]
			a2 = mem64[a0 + Lz4FrameEncParams.scratch]
			a3 = mem64[a0 + Lz4FrameEncParams.scratch_len]
			s_flags = mem32[a0 + Lz4FrameEncParams.flags]
			t0 = mem32[a0 + Lz4FrameEncParams.level]
			mem64[stack + frame.level] = t0
			mem64[stack + frame.scratch] = a2
			mem64[stack + frame.c_src] = s_src
			mem64[stack + frame.c_len] = s_rem

			if s_op == 0 then
				goto .fe_err
			end
			if s_rem ~= 0 then
				if s_src == 0 then
					goto .fe_err
				end
				if a2 == 0 then
					goto .fe_err
				end
				if t0 >=u 2 then
					movi @t1, LZ4HC_SCRATCH_BYTES
					if a3 <u t1 then
						goto .fe_err
					end
				else
					movi @t1, lz4.LZ4_SCRATCH_BYTES
					if a3 <u t1 then
						goto .fe_err
					end
				end
			end

			s_oend = s_op
			s_oend += a1
			if s_oend <u s_op then
				goto .fe_err
			end
			mem64[stack + frame.dst_base] = s_op

			// Determine block max size ID from (flags >> 4) & 7
			t0 = s_flags
			t0 >>= 4
			t0 &= 7
			if t0 == 0 then
				t0 = Lz4fBlkId.BLK_64K
			end
			if t0 == Lz4fBlkId.BLK_64K then
				movi @t1, 65536
			elseif t0 == Lz4fBlkId.BLK_256K then
				movi @t1, 262144
			elseif t0 == Lz4fBlkId.BLK_1M then
				movi @t1, 1048576
			elseif t0 == Lz4fBlkId.BLK_4M then
				movi @t1, 4194304
			else
				goto .fe_err
			end
			mem64[stack + frame.blk_max] = t1

			// Ensure space for maximum frame header (15 bytes)
			a1 = s_oend
			a1 -= s_op
			if a1 <u 15 then
				goto .fe_err
			end

			// Write 4-byte Magic 0x184D2204
			movi @a1, LZ4F_MAGIC
			mem32[s_op] = a1:32
			s_op += 4
			mem64[stack + frame.hdr_start] = s_op

			// Build FLG byte: Version=01 | B.Indep=1 | optional flags
			a1 = LZ4F_FLAG_VERSION | LZ4F_FLAG_B_INDEP
			t1 = s_flags
			t1 &= LZ4F_ENC_BLOCK_CHECKSUM
			if t1 ~= 0 then
				a1 |= LZ4F_FLAG_B_CHECKSUM
			end
			t1 = s_flags
			t1 &= LZ4F_ENC_CONTENT_CHECKSUM
			if t1 ~= 0 then
				a1 |= LZ4F_FLAG_C_CHECKSUM
			end
			t1 = s_flags
			t1 &= LZ4F_ENC_CONTENT_SIZE
			if t1 ~= 0 then
				a1 |= LZ4F_FLAG_C_SIZE
			end
			mem8[s_op] = a1:32
			s_op += 1

			// Write BD byte = (blk_id << 4)
			t0 <<= 4
			mem8[s_op] = t0:32
			s_op += 1

			// Optional 8-byte Content Size
			t1 = s_flags
			t1 &= LZ4F_ENC_CONTENT_SIZE
			if t1 ~= 0 then
				mem64[s_op] = s_rem
				s_op += 8
			end

			// Header Checksum: (XXH32(FLG..end_of_desc, 0) >> 8) & 0xFF
			a0 = mem64[stack + frame.hdr_start]
			a1 = s_op
			a1 -= a0
			a2 = 0
			invoke xxh.xxh32
			r0 >>= 8
			mem8[s_op] = r0:32
			s_op += 1

			// Compress blocks loop
			while s_rem ~= 0 do
				a2 = mem64[stack + frame.blk_max]
				if s_rem <u a2 then
					a2 = s_rem
				end
				// Need at least 4 bytes for block header + block data
				t0 = s_oend
				t0 -= s_op
				if t0 <u 4 then
					goto .fe_err
				end
				a3 = s_op
				a3 += 4
				t1 = s_oend
				t1 -= a3

				// Try compressing block into s_op + 4
				t0 = mem64[stack + frame.level]
				if t0 >=u 2 then
					addr_stack @a0, frame.cfg
					mem64[a0 + Lz4HcParams.src] = s_src
					mem64[a0 + Lz4HcParams.src_len] = a2
					mem64[a0 + Lz4HcParams.dst] = a3
					mem64[a0 + Lz4HcParams.dst_cap] = t1
					t1 = mem64[stack + frame.scratch]
					mem64[a0 + Lz4HcParams.scratch] = t1
					mem32[a0 + Lz4HcParams.level] = t0:32
					t0 = 0
					mem32[a0 + Lz4HcParams._pad] = t0:32
					invoke hc_compress
				else
					addr_stack @a0, frame.cfg
					mem64[a0 + lz4.Lz4CompressConfig.src] = s_src
					mem64[a0 + lz4.Lz4CompressConfig.src_len] = a2
					mem64[a0 + lz4.Lz4CompressConfig.dst] = a3
					mem64[a0 + lz4.Lz4CompressConfig.dst_cap] = t1
					t1 = mem64[stack + frame.scratch]
					mem64[a0 + lz4.Lz4CompressConfig.scratch] = t1
					invoke lz4.compress_cfg
				end

				// Preserve (comp_len, ok) before clobbering arg regs (a0==r0 on aapcs64, a2==r1 on sysv_x64)
				t0 = r0
				t1 = r1

				// Re-derive blk_len in a2
				a2 = mem64[stack + frame.blk_max]
				if s_rem <u a2 then
					a2 = s_rem
				end

				// If compressed succeeded AND comp_len < blk_len, emit compressed block; else raw
				if t1 ~= 0 then
					if t0 <u a2 then
						mem32[s_op] = t0:32
						a0 = s_op
						a0 += 4
						a1 = t0
						s_op = a0
						s_op += t0
						goto .fe_blk_chk
					end
				end

				// Emit uncompressed block (bit 31 set)
				t0 = s_oend
				t0 -= s_op
				t1 = a2
				t1 += 4
				if t0 <u t1 then
					goto .fe_err
				end
				movi @t0, 0x80000000
				t0 |= a2
				mem32[s_op] = t0:32
				s_op += 4
				a0 = s_op
				a1 = a2
				a3 = s_src
				t1 = a2
				while t1 >=u 8 do
					t0 = mem64[a3]
					mem64[s_op] = t0
					a3 += 8
					s_op += 8
					t1 -= 8
				end
				while t1 ~= 0 do
					t0 = mem8[a3]
					mem8[s_op] = t0:32
					a3 += 1
					s_op += 1
					t1 -= 1
				end

				.fe_blk_chk:
				// Optional 4-byte block checksum: a0 = block_data_ptr, a1 = block_data_len
				t0 = s_flags
				t0 &= LZ4F_ENC_BLOCK_CHECKSUM
				if t0 ~= 0 then
					t1 = s_oend
					t1 -= s_op
					if t1 <u 4 then
						goto .fe_err
					end
					a2 = 0
					invoke xxh.xxh32
					mem32[s_op] = r0:32
					s_op += 4
				end

				a2 = mem64[stack + frame.blk_max]
				if s_rem <u a2 then
					a2 = s_rem
				end
				s_src += a2
				s_rem -= a2
			end

			// Write 4-byte EndMark (0x00000000)
			t0 = s_oend
			t0 -= s_op
			if t0 <u 4 then
				goto .fe_err
			end
			t0 = 0
			mem32[s_op] = t0:32
			s_op += 4

			// Optional 4-byte Content Checksum
			t0 = s_flags
			t0 &= LZ4F_ENC_CONTENT_CHECKSUM
			if t0 ~= 0 then
				t1 = s_oend
				t1 -= s_op
				if t1 <u 4 then
					goto .fe_err
				end
				a0 = mem64[stack + frame.c_src]
				a1 = mem64[stack + frame.c_len]
				a2 = 0
				invoke xxh.xxh32
				mem32[s_op] = r0:32
				s_op += 4
			end

			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .fe_ret

			.fe_err:
			r0 = 0
			r1 = 0
			.fe_ret:
		end
		ret
	end

// frame_decompress(p: *const Lz4FrameDecParams) -> (out_len, ok)
frame_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_flg @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_base: u64, out_len_ptr: u64, frame_start_op: u64, blk_max: u64, c_size: u64, has_c_size: u64, blk_len: u64, dep: u8[40]), align 16
			if a0 == 0 then
				goto .fd_err
			end
			s_ip = mem64[a0 + Lz4FrameDecParams.src]
			a1 = mem64[a0 + Lz4FrameDecParams.src_len]
			s_op = mem64[a0 + Lz4FrameDecParams.dst]
			a2 = mem64[a0 + Lz4FrameDecParams.dst_cap]
			a3 = mem64[a0 + Lz4FrameDecParams.out_len]
			mem64[stack + frame.out_len_ptr] = a3
			mem64[stack + frame.dst_base] = s_op

			if s_ip == 0 then
				goto .fd_err
			end
			if a1 <u 7 then
				goto .fd_err
			end
			s_iend = s_ip
			s_iend += a1
			if s_iend <u s_ip then
				goto .fd_err
			end
			if a2 ~= 0 then
				if s_op == 0 then
					goto .fd_err
				end
			end
			s_oend = s_op
			s_oend += a2
			if s_oend <u s_op then
				goto .fd_err
			end

			.fd_next_frame:
			if s_ip >=u s_iend then
				goto .fd_success
			end
			t0 = s_iend
			t0 -= s_ip
			if t0 <u 4 then
				goto .fd_err
			end
			a0 = mem32[s_ip]
			s_ip += 4

			// Check Skippable Frame Magic (0x184D2A50..0x184D2A5F)
			movi @t0, LZ4F_SKIP_MAGIC_MIN
			if a0 >=u t0 then
				movi @t1, LZ4F_SKIP_MAGIC_MAX
				if a0 <=u t1 then
					t0 = s_iend
					t0 -= s_ip
					if t0 <u 4 then
						goto .fd_err
					end
					a1 = mem32[s_ip]
					s_ip += 4
					t0 = s_iend
					t0 -= s_ip
					if a1 >u t0 then
						goto .fd_err
					end
					s_ip += a1
					goto .fd_next_frame
				end
			end

			// Must be standard LZ4 Frame Magic 0x184D2204
			movi @t0, LZ4F_MAGIC
			if a0 ~= t0 then
				goto .fd_err
			end

			mem64[stack + frame.frame_start_op] = s_op

			// Need at least FLG + BD + HC (3 bytes)
			t0 = s_iend
			t0 -= s_ip
			if t0 <u 3 then
				goto .fd_err
			end
			a3 = s_ip
			s_flg = mem8[s_ip]
			s_ip += 1
			a1 = mem8[s_ip]
			s_ip += 1

			// Validate FLG: version bits 7..6 == 01, reserved bit 1 == 0
			t0 = s_flg
			t0 &= 0xc0
			if t0 ~= LZ4F_FLAG_VERSION then
				goto .fd_err
			end
			t0 = s_flg
			t0 &= 0x02
			if t0 ~= 0 then
				goto .fd_err
			end

			// Validate BD: reserved bits 7 and 3..0 == 0, block max ID in 4..7
			t0 = a1
			movi @t1, 0x8f
			t0 &= t1
			if t0 ~= 0 then
				goto .fd_err
			end
			a1 >>= 4
			if a1 == Lz4fBlkId.BLK_64K then
				movi @t1, 65536
			elseif a1 == Lz4fBlkId.BLK_256K then
				movi @t1, 262144
			elseif a1 == Lz4fBlkId.BLK_1M then
				movi @t1, 1048576
			elseif a1 == Lz4fBlkId.BLK_4M then
				movi @t1, 4194304
			else
				goto .fd_err
			end
			mem64[stack + frame.blk_max] = t1

			// Optional Content Size (8 bytes LE)
			t0 = 0
			mem64[stack + frame.has_c_size] = t0
			t0 = s_flg
			t0 &= LZ4F_FLAG_C_SIZE
			if t0 ~= 0 then
				t1 = s_iend
				t1 -= s_ip
				if t1 <u 9 then
					goto .fd_err
				end
				t0 = mem64[s_ip]
				mem64[stack + frame.c_size] = t0
				t0 = 1
				mem64[stack + frame.has_c_size] = t0
				s_ip += 8
			end

			// Optional DictID (4 bytes LE)
			t0 = s_flg
			t0 &= LZ4F_FLAG_DICT_ID
			if t0 ~= 0 then
				t1 = s_iend
				t1 -= s_ip
				if t1 <u 5 then
					goto .fd_err
				end
				s_ip += 4
			end

			// Verify Header Checksum HC = (XXH32(FLG..end_of_desc, 0) >> 8) & 0xFF
			t1 = s_iend
			t1 -= s_ip
			if t1 <u 1 then
				goto .fd_err
			end
			a0 = a3
			a1 = s_ip
			a1 -= a3
			a2 = 0
			invoke xxh.xxh32
			r0 >>= 8
			r0 &= 0xff
			t0 = mem8[s_ip]
			s_ip += 1
			if r0 ~= t0 then
				goto .fd_err
			end

			// Data blocks loop
			.fd_blk_loop:
			t0 = s_iend
			t0 -= s_ip
			if t0 <u 4 then
				goto .fd_err
			end
			a1 = mem32[s_ip]
			s_ip += 4
			if a1 == 0 then
				goto .fd_endmark
			end

			// Bit 31: 1 = uncompressed, 0 = compressed
			a2 = a1
			a2 >>= 31
			a1 &= 0x7fffffff
			t0 = mem64[stack + frame.blk_max]
			if a1 >u t0 then
				goto .fd_err
			end
			t0 = s_iend
			t0 -= s_ip
			if a1 >u t0 then
				goto .fd_err
			end
			mem64[stack + frame.blk_len] = a1

			// Optional block checksum verified over encoded block bytes
			t0 = s_flg
			t0 &= LZ4F_FLAG_B_CHECKSUM
			if t0 ~= 0 then
				t1 = a1
				t1 += 4
				t0 = s_iend
				t0 -= s_ip
				if t0 <u t1 then
					goto .fd_err
				end
				// Preserve a2 (is_uncomp) across xxh32 call via stack? Re-read from header-4!
				a0 = s_ip
				a2 = 0
				invoke xxh.xxh32
				a1 = mem64[stack + frame.blk_len]
				t0 = mem32[s_ip + a1]
				if r0:32 ~= t0:32 then
					goto .fd_err
				end
				a2 = mem32[s_ip - 4]
				a2 >>= 31
			end

			if a2 ~= 0 then
				// Uncompressed block
				t0 = s_oend
				t0 -= s_op
				if a1 >u t0 then
					goto .fd_err
				end
				a0 = s_ip
				t1 = a1
				while t1 >=u 8 do
					t0 = mem64[a0]
					mem64[s_op] = t0
					a0 += 8
					s_op += 8
					t1 -= 8
				end
				while t1 ~= 0 do
					t0 = mem8[a0]
					mem8[s_op] = t0:32
					a0 += 1
					s_op += 1
					t1 -= 1
				end
			else
				// Compressed block
				t0 = s_flg
				t0 &= LZ4F_FLAG_B_INDEP
				if t0 ~= 0 then
					a0 = s_ip
					a2 = s_op
					a3 = s_oend
					a3 -= s_op
					invoke lz4.decompress
				else
					addr_stack @a0, frame.dep
					mem64[a0 + _Lz4DepDec.src] = s_ip
					mem64[a0 + _Lz4DepDec.src_len] = a1
					t0 = mem64[stack + frame.frame_start_op]
					mem64[a0 + _Lz4DepDec.dst_base] = t0
					mem64[a0 + _Lz4DepDec.dst_cur] = s_op
					mem64[a0 + _Lz4DepDec.dst_end] = s_oend
					invoke _decompress_dep
				end
				if r1 == 0 then
					goto .fd_err
				end
				t0 = mem64[stack + frame.blk_max]
				if r0 >u t0 then
					goto .fd_err
				end
				s_op += r0
			end

			a1 = mem64[stack + frame.blk_len]
			s_ip += a1
			t0 = s_flg
			t0 &= LZ4F_FLAG_B_CHECKSUM
			if t0 ~= 0 then
				s_ip += 4
			end
			goto .fd_blk_loop

			.fd_endmark:
			// Verify optional Content Size
			t0 = mem64[stack + frame.has_c_size]
			if t0 ~= 0 then
				t1 = s_op
				a0 = mem64[stack + frame.frame_start_op]
				t1 -= a0
				a1 = mem64[stack + frame.c_size]
				if t1 ~= a1 then
					goto .fd_err
				end
			end

			// Verify optional Content Checksum
			t0 = s_flg
			t0 &= LZ4F_FLAG_C_CHECKSUM
			if t0 ~= 0 then
				t1 = s_iend
				t1 -= s_ip
				if t1 <u 4 then
					goto .fd_err
				end
				a0 = mem64[stack + frame.frame_start_op]
				a1 = s_op
				a1 -= a0
				a2 = 0
				invoke xxh.xxh32
				t0 = mem32[s_ip]
				s_ip += 4
				if r0:32 ~= t0:32 then
					goto .fd_err
				end
			end
			goto .fd_next_frame

			.fd_success:
			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			a3 = mem64[stack + frame.out_len_ptr]
			if a3 ~= 0 then
				mem64[a3] = r0
			end
			r1 = 1
			goto .fd_ret

			.fd_err:
			r0 = 0
			r1 = 0
			.fd_ret:
		end
		ret
	end
end
