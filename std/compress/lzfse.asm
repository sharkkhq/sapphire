// std/compress/lzfse.asm — Layer 1: Apple LZVN & LZFSE Frame Codec (6-ABI Portable)
// Dependencies: std/enc/fse.asm (freestanding, caller-owned 16 KiB scratch, zero global state)
// Regions: text

module_version 1, 0, 0

import "std/enc/fse.asm" as fse

SCRATCH_BYTES   = 16384       // 4096 * u32 hash table
MAX_BLOCK_BYTES = 65536
BLOCK_RAW       = 0x2D787662  // "bvx-"
BLOCK_LZVN      = 0x6E787662  // "bvxn"
BLOCK_EOF       = 0x24787662  // "bvx$"
FSE_NORM_BYTES  = fse.FseNorm.SIZE

// ---- 6-ABI LZFSE / LZVN Descriptor (40 bytes) ----
struct LzfseParams, layout=c
	src:     u64
	src_len: u64
	dst:     u64
	dst_cap: u64
	scratch: u64
end
assert LzfseParams.src == 0
assert LzfseParams.src_len == 8
assert LzfseParams.dst == 16
assert LzfseParams.dst_cap == 24
assert LzfseParams.scratch == 32
assert LzfseParams.SIZE == 40

// hydro: function compress_bound(src_len: usize): usize
contract compress_bound
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function lzvn_compress(p: *const LzfseParams): (usize, bool)
contract lzvn_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function lzvn_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract lzvn_decompress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function compress(p: *const LzfseParams): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function decompress(p: *const LzfseParams): (usize, bool)
contract decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

region text, align=16

compress_bound:
	do
		let src_len @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp = src_len
		tmp >>= 4
		res := src_len
		res += tmp
		res += 64
		ret
	end

// lzvn_compress(p: *const LzfseParams) -> (out_len, ok)
lzvn_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_ip @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_scr @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_len: u64, dst_base: u64, anchor: u64, ip_limit: u64, match_off: u64, match_len: u64, prev_d: u64), align 16
			if a0 == 0 then
				goto .vc_err
			end
			s_src = mem64[a0 + LzfseParams.src]
			a1 = mem64[a0 + LzfseParams.src_len]
			s_op = mem64[a0 + LzfseParams.dst]
			a2 = mem64[a0 + LzfseParams.dst_cap]
			s_scr = mem64[a0 + LzfseParams.scratch]

			if s_op == 0 then
				goto .vc_err
			end
			t0 = a1
			t0 >>= 32
			if t0 ~= 0 then
				goto .vc_err
			end
			s_oend = s_op
			s_oend += a2
			if s_oend <u s_op then
				goto .vc_err
			end
			mem64[stack + frame.dst_base] = s_op
			mem64[stack + frame.src_len] = a1
			t0 = 0
			mem64[stack + frame.anchor] = t0
			mem64[stack + frame.prev_d] = t0

			if a1 == 0 then
				goto .vc_eos
			end
			if s_src == 0 then
				goto .vc_err
			end
			if s_scr == 0 then
				goto .vc_err
			end

			// Zero 16 KiB hash table (2048 qwords)
			t1 = 2048
			a0 = s_scr
			while t1 ~= 0 do
				mem64[a0] = t0
				a0 += 8
				t1 -= 1
			end

			if a1 <u 12 then
				goto .vc_tail
			end

			t0 = a1
			t0 -= 8
			mem64[stack + frame.ip_limit] = t0

			// Hash position 0, start at ip = 1
			a0 = mem32[s_src]
			movi @t1, 0x9e3779b1
			a0:32 *= t1:32
			a0:32 >>= 20
			t0 = 0
			mem32[s_scr + a0 * 4] = t0:32

			s_ip = 1
			a3 = 0

			.vc_loop:
			t0 = mem64[stack + frame.ip_limit]
			if s_ip >u t0 then
				goto .vc_tail
			end

			a0 = mem32[s_src + s_ip]
			movi @t1, 0x9e3779b1
			a1:32 = a0:32
			a1:32 *= t1:32
			a1:32 >>= 20
			a2 = mem32[s_scr + a1 * 4]
			mem32[s_scr + a1 * 4] = s_ip:32

			if s_ip <=u a2 then
				goto .vc_miss
			end
			t0 = s_ip
			t0 -= a2
			t1 = t0
			t1 >>= 16
			if t1 ~= 0 then
				goto .vc_miss
			end
			t1 = mem32[s_src + a2]
			if a0:32 ~= t1:32 then
				goto .vc_miss
			end

			// Match found! Extend from 4 bytes
			mem64[stack + frame.match_off] = t0
			a3 = 4
			a1 = mem64[stack + frame.src_len]
			a1 -= s_ip
			a1 -= 4
			a0 = s_src
			a0 += s_ip
			a0 += 4
			a2 += s_src
			a2 += 4

			while a1 >=u 8 do
				t0 = mem64[a0]
				t1 = mem64[a2]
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
					goto .vc_emit
				end
				a0 += 8
				a2 += 8
				a3 += 8
				a1 -= 8
			end
			while a1 ~= 0 do
				t0 = mem8[a0]
				t1 = mem8[a2]
				if t0 ~= t1 then
					goto .vc_emit
				end
				a0 += 1
				a2 += 1
				a3 += 1
				a1 -= 1
			end
			goto .vc_emit

			.vc_miss:
			a3 += 1
			t0 = a3
			t0 >>= 5
			t0 += 1
			s_ip += t0
			goto .vc_loop

			.vc_emit:
			mem64[stack + frame.match_len] = a3

			// Flush excess literals until remaining L = s_ip - anchor <= 3
			.vc_flush_lits:
			a0 = s_ip
			a2 = mem64[stack + frame.anchor]
			a0 -= a2
			if a0 >u 3 then
				if a0 >=u 16 then
					a1 = a0
					if a1 >u 271 then
						a1 = 271
					end
					t0 = s_oend
					t0 -= s_op
					t1 = a1
					t1 += 2
					if t0 <u t1 then
						goto .vc_err
					end
					t0 = 0xf0
					mem8[s_op] = t0:32
					t0 = a1
					t0 -= 16
					mem8[s_op + 1] = t0:32
					s_op += 2
				else
					a1 = a0
					t0 = s_oend
					t0 -= s_op
					t1 = a1
					t1 += 1
					if t0 <u t1 then
						goto .vc_err
					end
					t0 = a1
					t0 |= 0xf0
					mem8[s_op] = t0:32
					s_op += 1
				end
				a3 = s_src
				a3 += a2
				a2 += a1
				mem64[stack + frame.anchor] = a2
				while a1 >=u 8 do
					t0 = mem64[a3]
					mem64[s_op] = t0
					a3 += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[a3]
					mem8[s_op] = t0:32
					a3 += 1
					s_op += 1
					a1 -= 1
				end
				goto .vc_flush_lits
			end

			// Now a0 = L in 0..3, a1 = M (>= 4), a2 = D (1..65535)
			a1 = mem64[stack + frame.match_len]
			a2 = mem64[stack + frame.match_off]

			// Max inline match length for sml_d/lrg_d/pre_d is 10 - 2*L
			a3 = 10
			t0 = a0
			t0 <<= 1
			a3 -= t0

			// 1) Try pre_d if D == prev_d
			t0 = mem64[stack + frame.prev_d]
			if a2 == t0 then
				if a0 == 0 then
					// Emit all M via sml_m / lrg_m below
					goto .vc_rem_match
				end
				// pre_d 1-byte header
				t0 = s_oend
				t0 -= s_op
				t1 = a0
				t1 += 1
				if t0 <u t1 then
					goto .vc_err
				end
				if a1 <u a3 then
					a3 = a1
				end
				t0 = a0
				t0 <<= 6
				t1 = a3
				t1 -= 3
				t1 <<= 3
				t0 |= t1
				t0 |= 6
				mem8[s_op] = t0:32
				s_op += 1
				a1 -= a3
				goto .vc_emit_small_lits
			end

			// Update prev_d = D
			mem64[stack + frame.prev_d] = a2

			// 2) Try sml_d if D <= 1535
			if a2 <=u 1535 then
				t0 = s_oend
				t0 -= s_op
				t1 = a0
				t1 += 2
				if t0 <u t1 then
					goto .vc_err
				end
				if a1 <u a3 then
					a3 = a1
				end
				t0 = a0
				t0 <<= 6
				t1 = a3
				t1 -= 3
				t1 <<= 3
				t0 |= t1
				t1 = a2
				t1 >>= 8
				t0 |= t1
				mem8[s_op] = t0:32
				mem8[s_op + 1] = a2:32
				s_op += 2
				a1 -= a3
				goto .vc_emit_small_lits
			end

			// 3) Try med_d if D <= 16383
			movi @t0, 16383
			if a2 <=u t0 then
				t0 = s_oend
				t0 -= s_op
				t1 = a0
				t1 += 3
				if t0 <u t1 then
					goto .vc_err
				end
				a3 = 34
				if a1 <u a3 then
					a3 = a1
				end
				a1 -= a3
				a3 -= 3
				t0 = a0
				t0 <<= 3
				movi @t1, 0xa0
				t0 |= t1
				t1 = a3
				t1 >>= 2
				t0 |= t1
				mem8[s_op] = t0:32
				t0 = a2
				t0 &= 0x3f
				t0 <<= 2
				t1 = a3
				t1 &= 3
				t0 |= t1
				mem8[s_op + 1] = t0:32
				t0 = a2
				t0 >>= 6
				mem8[s_op + 2] = t0:32
				s_op += 3
				goto .vc_emit_small_lits
			end

			// 4) lrg_d (D in 16384..65535)
			t0 = s_oend
			t0 -= s_op
			t1 = a0
			t1 += 3
			if t0 <u t1 then
				goto .vc_err
			end
			if a1 <u a3 then
				a3 = a1
			end
			t0 = a0
			t0 <<= 6
			t1 = a3
			t1 -= 3
			t1 <<= 3
			t0 |= t1
			t0 |= 7
			mem8[s_op] = t0:32
			mem16[s_op + 1] = a2:32
			s_op += 3
			a1 -= a3

			.vc_emit_small_lits:
			if a0 ~= 0 then
				a3 = mem64[stack + frame.anchor]
				a3 += s_src
				while a0 ~= 0 do
					t0 = mem8[a3]
					mem8[s_op] = t0:32
					a3 += 1
					s_op += 1
					a0 -= 1
				end
			end

			.vc_rem_match:
			// Emit remaining match length a1 via sml_m / lrg_m
			while a1 ~= 0 do
				if a1 >=u 16 then
					a2 = a1
					if a2 >u 271 then
						a2 = 271
					end
					t0 = s_oend
					t0 -= s_op
					if t0 <u 2 then
						goto .vc_err
					end
					t0 = 0xe0
					mem8[s_op] = t0:32
					t0 = a2
					t0 -= 16
					mem8[s_op + 1] = t0:32
					s_op += 2
					a1 -= a2
				else
					if s_op >=u s_oend then
						goto .vc_err
					end
					t0 = a1
					t0 |= 0xe0
					mem8[s_op] = t0:32
					s_op += 1
					a1 = 0
				end
			end

			t0 = mem64[stack + frame.match_len]
			s_ip += t0
			mem64[stack + frame.anchor] = s_ip
			a3 = 0
			goto .vc_loop

			.vc_tail:
			a0 = mem64[stack + frame.src_len]
			a2 = mem64[stack + frame.anchor]
			a0 -= a2
			while a0 ~= 0 do
				if a0 >=u 16 then
					a1 = a0
					if a1 >u 271 then
						a1 = 271
					end
					t0 = s_oend
					t0 -= s_op
					t1 = a1
					t1 += 2
					if t0 <u t1 then
						goto .vc_err
					end
					t0 = 0xf0
					mem8[s_op] = t0:32
					t0 = a1
					t0 -= 16
					mem8[s_op + 1] = t0:32
					s_op += 2
				else
					a1 = a0
					t0 = s_oend
					t0 -= s_op
					t1 = a1
					t1 += 1
					if t0 <u t1 then
						goto .vc_err
					end
					t0 = a1
					t0 |= 0xf0
					mem8[s_op] = t0:32
					s_op += 1
				end
				a3 = s_src
				a3 += a2
				a2 += a1
				a0 -= a1
				while a1 >=u 8 do
					t0 = mem64[a3]
					mem64[s_op] = t0
					a3 += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[a3]
					mem8[s_op] = t0:32
					a3 += 1
					s_op += 1
					a1 -= 1
				end
			end

			.vc_eos:
			// Emit 8-byte LZVN EOS: 0x06 followed by 7 zero bytes
			t0 = s_oend
			t0 -= s_op
			if t0 <u 8 then
				goto .vc_err
			end
			t0 = 6
			mem64[s_op] = t0
			s_op += 8

			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .vc_ret

			.vc_err:
			r0 = 0
			r1 = 0
			.vc_ret:
		end
		ret
	end

// lzvn_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize) -> (out_len, ok)
lzvn_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_dst_base @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prev_d: u64), align 16
			if a0 == 0 then
				goto .vd_err
			end
			if a1 == 0 then
				goto .vd_err
			end
			s_ip = a0
			s_iend = a0
			s_iend += a1
			if s_iend <u s_ip then
				goto .vd_err
			end
			s_op = a2
			s_dst_base = a2
			if a3 ~= 0 then
				if a2 == 0 then
					goto .vd_err
				end
			end
			s_oend = a2
			s_oend += a3
			if s_oend <u s_op then
				goto .vd_err
			end
			t0 = 0
			mem64[stack + frame.prev_d] = t0

			.vd_loop:
			if s_ip >=u s_iend then
				goto .vd_err
			end
			a0 = mem8[s_ip]
			s_ip += 1

			// EOS (0x06)
			if a0 == 0x06 then
				goto .vd_done
			end
			// NOP (0x0E or 0x16)
			if a0 == 0x0e then
				goto .vd_loop
			end
			if a0 == 0x16 then
				goto .vd_loop
			end

			// Literals only: 0xF0 (lrg_l) or 0xF1..0xFF (sml_l)
			if a0 >=u 0xf0 then
				if a0 == 0xf0 then
					if s_ip >=u s_iend then
						goto .vd_err
					end
					a1 = mem8[s_ip]
					s_ip += 1
					a1 += 16
				else
					a1 = a0
					a1 &= 0x0f
				end
				t0 = s_iend
				t0 -= s_ip
				if a1 >u t0 then
					goto .vd_err
				end
				t0 = s_oend
				t0 -= s_op
				if a1 >u t0 then
					goto .vd_err
				end
				while a1 >=u 8 do
					t0 = mem64[s_ip]
					mem64[s_op] = t0
					s_ip += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[s_ip]
					mem8[s_op] = t0:32
					s_ip += 1
					s_op += 1
					a1 -= 1
				end
				goto .vd_loop
			end

			// Match only with prev_d: 0xE0 (lrg_m) or 0xE1..0xEF (sml_m)
			if a0 >=u 0xe0 then
				if a0 == 0xe0 then
					if s_ip >=u s_iend then
						goto .vd_err
					end
					a2 = mem8[s_ip]
					s_ip += 1
					a2 += 16
				else
					a2 = a0
					a2 &= 0x0f
				end
				a1 = 0
				a3 = mem64[stack + frame.prev_d]
				goto .vd_copy_lm
			end

			// Medium distance: 0xA0..0xBF
			if a0 >=u 0xa0 then
				if a0 <=u 0xbf then
					t0 = s_iend
					t0 -= s_ip
					if t0 <u 2 then
						goto .vd_err
					end
					t0 = mem8[s_ip]
					t1 = mem8[s_ip + 1]
					s_ip += 2
					a1 = a0
					a1 >>= 3
					a1 &= 3
					a2 = a0
					a2 &= 7
					a2 <<= 2
					a3 = t0
					a3 &= 3
					a2 |= a3
					a2 += 3
					a3 = t0
					a3 >>= 2
					t1 <<= 6
					a3 |= t1
					mem64[stack + frame.prev_d] = a3
					goto .vd_copy_lm
				end
			end

			// Reject undefined ranges 0x70..0x7F and 0xD0..0xDF
			if a0 >=u 0x70 then
				if a0 <=u 0x7f then
					goto .vd_err
				end
			end
			if a0 >=u 0xd0 then
				goto .vd_err
			end

			// Decode L and M for sml_d / pre_d / lrg_d
			a1 = a0
			a1 >>= 6
			a2 = a0
			a2 >>= 3
			a2 &= 7
			a2 += 3
			t0 = a0
			t0 &= 7

			if t0 == 6 then
				// pre_d (valid only for opc >= 0x40; 0x1E..0x3E are undefined)
				if a0 <u 0x40 then
					goto .vd_err
				end
				a3 = mem64[stack + frame.prev_d]
			elseif t0 == 7 then
				// lrg_d (2-byte LE distance)
				t1 = s_iend
				t1 -= s_ip
				if t1 <u 2 then
					goto .vd_err
				end
				a3 = mem16[s_ip]
				s_ip += 2
				mem64[stack + frame.prev_d] = a3
			else
				// sml_d (low3 << 8 | next_byte)
				if s_ip >=u s_iend then
					goto .vd_err
				end
				t1 = mem8[s_ip]
				s_ip += 1
				a3 = t0
				a3 <<= 8
				a3 |= t1
				mem64[stack + frame.prev_d] = a3
			end

			.vd_copy_lm:
			// a1 = L (0..3), a2 = M (>= 1), a3 = D
			if a1 ~= 0 then
				t0 = s_iend
				t0 -= s_ip
				if a1 >u t0 then
					goto .vd_err
				end
				t0 = s_oend
				t0 -= s_op
				if a1 >u t0 then
					goto .vd_err
				end
				while a1 ~= 0 do
					t0 = mem8[s_ip]
					mem8[s_op] = t0:32
					s_ip += 1
					s_op += 1
					a1 -= 1
				end
			end

			if a3 == 0 then
				goto .vd_err
			end
			t0 = s_op
			t0 -= s_dst_base
			if a3 >u t0 then
				goto .vd_err
			end
			t0 = s_oend
			t0 -= s_op
			if a2 >u t0 then
				goto .vd_err
			end

			a0 = s_op
			a0 -= a3
			if a3 >=u 8 then
				while a2 >=u 8 do
					t0 = mem64[a0]
					mem64[s_op] = t0
					a0 += 8
					s_op += 8
					a2 -= 8
				end
			end
			while a2 ~= 0 do
				t0 = mem8[a0]
				mem8[s_op] = t0:32
				a0 += 1
				s_op += 1
				a2 -= 1
			end
			goto .vd_loop

			.vd_done:
			r0 = s_op
			r0 -= s_dst_base
			r1 = 1
			goto .vd_ret

			.vd_err:
			r0 = 0
			r1 = 0
			.vd_ret:
		end
		ret
	end

// compress(p: *const LzfseParams) -> (out_len, ok)
// Emits Apple LZFSE frame with bvxn (LZVN) / bvx- (raw) blocks and bvx$ EOF marker.
compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_rem @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_scr @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst_base: u64, blk_len: u64, sub: u8[40]), align 16
			if a0 == 0 then
				goto .fc_err
			end
			s_src = mem64[a0 + LzfseParams.src]
			s_rem = mem64[a0 + LzfseParams.src_len]
			s_op = mem64[a0 + LzfseParams.dst]
			a1 = mem64[a0 + LzfseParams.dst_cap]
			s_scr = mem64[a0 + LzfseParams.scratch]

			if s_op == 0 then
				goto .fc_err
			end
			if s_rem ~= 0 then
				if s_src == 0 then
					goto .fc_err
				end
				if s_scr == 0 then
					goto .fc_err
				end
			end
			s_oend = s_op
			s_oend += a1
			if s_oend <u s_op then
				goto .fc_err
			end
			mem64[stack + frame.dst_base] = s_op

			while s_rem ~= 0 do
				movi @a2, MAX_BLOCK_BYTES
				if s_rem <u a2 then
					a2 = s_rem
				end
				mem64[stack + frame.blk_len] = a2

				// Try LZVN block if at least 12 bytes remain for bvxn header
				t0 = s_oend
				t0 -= s_op
				if t0 >=u 12 then
					addr_stack @a0, frame.sub
					mem64[a0 + LzfseParams.src] = s_src
					mem64[a0 + LzfseParams.src_len] = a2
					a3 = s_op
					a3 += 12
					mem64[a0 + LzfseParams.dst] = a3
					t1 = s_oend
					t1 -= a3
					mem64[a0 + LzfseParams.dst_cap] = t1
					mem64[a0 + LzfseParams.scratch] = s_scr
					invoke lzvn_compress

					t0 = r0
					t1 = r1
					a2 = mem64[stack + frame.blk_len]
					if t1 ~= 0 then
						if t0 <u a2 then
							movi @a3, BLOCK_LZVN
							mem32[s_op] = a3:32
							mem32[s_op + 4] = a2:32
							mem32[s_op + 8] = t0:32
							s_op += 12
							s_op += t0
							s_src += a2
							s_rem -= a2
							continue
						end
					end
				end

				// Fallback: emit bvx- uncompressed block
				a2 = mem64[stack + frame.blk_len]
				t0 = s_oend
				t0 -= s_op
				t1 = a2
				t1 += 8
				if t0 <u t1 then
					goto .fc_err
				end
				movi @a3, BLOCK_RAW
				mem32[s_op] = a3:32
				mem32[s_op + 4] = a2:32
				s_op += 8
				a0 = s_src
				t1 = a2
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
				s_src += a2
				s_rem -= a2
			end

			// Emit 4-byte bvx$ EOF marker
			t0 = s_oend
			t0 -= s_op
			if t0 <u 4 then
				goto .fc_err
			end
			movi @a3, BLOCK_EOF
			mem32[s_op] = a3:32
			s_op += 4

			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .fc_ret

			.fc_err:
			r0 = 0
			r1 = 0
			.fc_ret:
		end
		ret
	end

// decompress(p: *const LzfseParams) -> (out_len, ok)
// Decodes Apple LZFSE frames containing bvx- (raw), bvxn (LZVN), and bvx$ (EOF) blocks.
decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_dst_base @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n_raw: u64, n_pay: u64), align 16
			if a0 == 0 then
				goto .fd_err
			end
			s_ip = mem64[a0 + LzfseParams.src]
			a1 = mem64[a0 + LzfseParams.src_len]
			s_op = mem64[a0 + LzfseParams.dst]
			a2 = mem64[a0 + LzfseParams.dst_cap]
			s_dst_base = s_op

			if s_ip == 0 then
				goto .fd_err
			end
			if a1 <u 4 then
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

			.fd_loop:
			t0 = s_iend
			t0 -= s_ip
			if t0 <u 4 then
				goto .fd_err
			end
			a0 = mem32[s_ip]
			s_ip += 4

			movi @t0, BLOCK_EOF
			if a0 == t0 then
				r0 = s_op
				r0 -= s_dst_base
				r1 = 1
				goto .fd_ret
			end

			movi @t0, BLOCK_RAW
			if a0 == t0 then
				t1 = s_iend
				t1 -= s_ip
				if t1 <u 4 then
					goto .fd_err
				end
				a1 = mem32[s_ip]
				s_ip += 4
				t1 = s_iend
				t1 -= s_ip
				if a1 >u t1 then
					goto .fd_err
				end
				t1 = s_oend
				t1 -= s_op
				if a1 >u t1 then
					goto .fd_err
				end
				while a1 >=u 8 do
					t0 = mem64[s_ip]
					mem64[s_op] = t0
					s_ip += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[s_ip]
					mem8[s_op] = t0:32
					s_ip += 1
					s_op += 1
					a1 -= 1
				end
				goto .fd_loop
			end

			movi @t0, BLOCK_LZVN
			if a0 == t0 then
				t1 = s_iend
				t1 -= s_ip
				if t1 <u 8 then
					goto .fd_err
				end
				a1 = mem32[s_ip]
				a2 = mem32[s_ip + 4]
				s_ip += 8
				t1 = s_iend
				t1 -= s_ip
				if a2 >u t1 then
					goto .fd_err
				end
				t1 = s_oend
				t1 -= s_op
				if a1 >u t1 then
					goto .fd_err
				end
				mem64[stack + frame.n_raw] = a1
				mem64[stack + frame.n_pay] = a2

				a0 = s_ip
				a3 = a1
				a1 = a2
				a2 = s_op
				invoke lzvn_decompress
				if r1 == 0 then
					goto .fd_err
				end
				t0 = mem64[stack + frame.n_raw]
				if r0 ~= t0 then
					goto .fd_err
				end
				s_op += r0
				t1 = mem64[stack + frame.n_pay]
				s_ip += t1
				goto .fd_loop
			end

			// Unknown block magic
			.fd_err:
			r0 = 0
			r1 = 0
			.fd_ret:
		end
		ret
	end
end
