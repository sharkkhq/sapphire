// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/md2.asm — Layer 1: RFC 1319 MD2 Message-Digest Algorithm
// Zero OS, zero syscalls, zero heap allocation, 0 bytes emitted on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.

module_version 1, 0, 0

DIGEST_SIZE = 16
BLOCK_SIZE = 16

struct Md2Ctx
	state: u8[48] // +0..47   X[0..47] (X[0..15] is running digest)
	cksum: u8[16] // +48..63  checksum C[0..15]
	buf: u8[16] // +64..79  partial 16-byte block
	buf_len: u32 // +80..83  buffered bytes (0..15)
	pad0: u32 // +84..87
end
assert Md2Ctx.SIZE == 88

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

// hydro: function init(ctx: *Md2Ctx)
contract init
	inputs abi.arg0
	outputs none
	clobbers abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _compress
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _cksum_block
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function update(ctx: *Md2Ctx, data: *const u8, len: usize)
contract update
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function finish(ctx: *Md2Ctx, out: *u8)
contract finish
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function hash(data: *const u8, len: usize, out: *u8)
contract hash
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
_sbox:
	byte 41, 46, 67, 201, 162, 216, 124, 1, 61, 54, 84, 161, 236, 240, 6, 19
	byte 98, 167, 5, 243, 192, 199, 115, 140, 152, 147, 43, 217, 188, 76, 130, 202
	byte 30, 155, 87, 60, 253, 212, 224, 22, 103, 66, 111, 24, 138, 23, 229, 18
	byte 190, 78, 196, 214, 218, 158, 222, 73, 160, 251, 245, 142, 187, 47, 238, 122
	byte 169, 104, 121, 145, 21, 178, 7, 63, 148, 194, 16, 137, 11, 34, 95, 33
	byte 128, 127, 93, 154, 90, 144, 50, 39, 53, 62, 204, 231, 191, 247, 151, 3
	byte 255, 25, 48, 179, 72, 165, 181, 209, 215, 94, 146, 42, 172, 86, 170, 198
	byte 79, 184, 56, 210, 150, 164, 125, 182, 118, 252, 107, 226, 156, 116, 4, 241
	byte 69, 157, 112, 89, 100, 113, 135, 32, 134, 91, 207, 101, 230, 45, 168, 2
	byte 27, 96, 37, 173, 174, 176, 185, 246, 28, 70, 97, 105, 52, 64, 126, 15
	byte 85, 71, 163, 35, 221, 81, 175, 58, 195, 92, 249, 206, 186, 197, 234, 38
	byte 44, 83, 13, 110, 133, 40, 132, 9, 211, 223, 205, 244, 65, 129, 77, 82
	byte 106, 220, 55, 200, 108, 193, 171, 250, 36, 225, 123, 8, 12, 189, 177, 74
	byte 120, 136, 149, 139, 227, 99, 232, 109, 233, 203, 213, 254, 59, 0, 29, 57
	byte 242, 239, 183, 14, 102, 88, 208, 228, 166, 119, 114, 248, 235, 117, 75, 10
	byte 49, 68, 80, 180, 143, 237, 31, 26, 219, 153, 141, 51, 159, 17, 131, 20

	// init(arg0=Md2Ctx*)
	align 16
init:
	do
		let ctx @ abi.arg0, idx @ abi.arg1, zero @ abi.t0
		zero = 0
		idx = 0
		while idx <u 11 do
			mem64[ctx + idx * 8] = zero
			idx += 1
		end
		ret
	end

// _cksum_block(arg0=Md2Ctx*, arg1=const u8* block16)
align 16
_cksum_block:
	do
		let ctx @ abi.arg0, blk @ abi.arg1
		let ckp @ abi.arg2, sbp @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let lval @ abi.s0, idx @ abi.s1

		frame save abi.s0, abi.s1, align 16
			ckp = ctx
			ckp += Md2Ctx.cksum
			addr.near @sbp, _sbox
			lval = mem8[ckp + 15]
			idx = 0
			while idx <u 16 do
				tmp0 = mem8[blk + idx]
				tmp0 ~= lval
				tmp0 &= 255
				tmp1 = mem8[sbp + tmp0]
				tmp0 = mem8[ckp + idx]
				tmp0 ~= tmp1
				mem8[ckp + idx] = tmp0
				lval = tmp0
				idx += 1
			end
		end
		ret
	end

// _compress(arg0=Md2Ctx*, arg1=const u8* block16)
align 16
_compress:
	do
		let ctx @ abi.arg0, blk @ abi.arg1
		let sbp @ abi.arg2, tval @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let jidx @ abi.s0, kidx @ abi.s1, stp @ abi.s2

		frame save abi.s0, abi.s1, abi.s2, align 16
			stp = ctx
			addr.near @sbp, _sbox

			// X[16..31] = block[0..15]; X[32..47] = X[16..31] ^ X[0..15]
			jidx = 0
			while jidx <u 16 do
				tmp0 = mem8[blk + jidx]
				tmp1 = stp
				tmp1 += jidx
				mem8[tmp1 + 16] = tmp0
				kidx = mem8[stp + jidx]
				tmp0 ~= kidx
				mem8[tmp1 + 32] = tmp0
				jidx += 1
			end

			// 18 rounds over 48 state bytes
			tval = 0
			jidx = 0
			while jidx <u 18 do
				kidx = 0
				while kidx <u 48 do
					tmp0 = mem8[stp + kidx]
					tmp1 = mem8[sbp + tval]
					tmp0 ~= tmp1
					tmp0 &= 255
					mem8[stp + kidx] = tmp0
					tval = tmp0
					kidx += 1
				end
				tval += jidx
				tval &= 255
				jidx += 1
			end
		end
		ret
	end

// update(arg0=Md2Ctx*, arg1=const u8* data, arg2=usize len)
align 16
update:
	do
		let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let take @ abi.arg2, dst_p @ abi.arg3, idx @ abi.arg0
		let tmp0 @ abi.t0
		let ctx @ abi.s0, src @ abi.s1, rem @ abi.s2, blen @ abi.s3

		if len_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = ctx_in
			src = data_in
			rem = len_in
			blen = mem32[ctx + Md2Ctx.buf_len]

			if blen ~= 0 then
				take = 16
				take -= blen
				if rem <u take then
					take = rem
				end
				dst_p = ctx
				dst_p += Md2Ctx.buf
				dst_p += blen
				idx = 0
				while idx <u take do
					tmp0 = mem8[src + idx]
					mem8[dst_p + idx] = tmp0
					idx += 1
				end
				src += take
				rem -= take
				blen += take
				if blen == 16 then
					a0 = ctx
					a1 = ctx
					a1 += Md2Ctx.buf
					invoke _cksum_block
					a0 = ctx
					a1 = ctx
					a1 += Md2Ctx.buf
					invoke _compress
					blen = 0
				end
			end

			while rem >=u 16 do
				a0 = ctx
				a1 = src
				invoke _cksum_block
				a0 = ctx
				a1 = src
				invoke _compress
				src += 16
				rem -= 16
			end

			if rem ~= 0 then
				dst_p = ctx
				dst_p += Md2Ctx.buf
				idx = 0
				while idx <u rem do
					tmp0 = mem8[src + idx]
					mem8[dst_p + idx] = tmp0
					idx += 1
				end
				blen = rem
			end

			mem32[ctx + Md2Ctx.buf_len] = blen
		end
		ret
	end

// finish(arg0=Md2Ctx*, arg1=u8[16]* out)
align 16
finish:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let blen @ abi.arg2, buf_p @ abi.arg3, idx @ abi.arg0
		let tmp0 @ abi.t0
		let ctx @ abi.s0, outp @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = ctx_in
			outp = out_in

			blen = mem32[ctx + Md2Ctx.buf_len]
			tmp0 = 16
			tmp0 -= blen
			buf_p = ctx
			buf_p += Md2Ctx.buf
			while blen <u 16 do
				mem8[buf_p + blen] = tmp0
				blen += 1
			end

			// Process final padded block (checksum + compress)
			a0 = ctx
			a1 = ctx
			a1 += Md2Ctx.buf
			invoke _cksum_block

			a0 = ctx
			a1 = ctx
			a1 += Md2Ctx.buf
			invoke _compress

			// Process checksum block (compress only)
			a0 = ctx
			a1 = ctx
			a1 += Md2Ctx.cksum
			invoke _compress

			// Copy digest X[0..15] to out
			idx = 0
			while idx <u 16 do
				tmp0 = mem8[ctx + idx]
				mem8[outp + idx] = tmp0
				idx += 1
			end
		end
		ret
	end

// hash(arg0=const u8* data, arg1=usize len, arg2=u8[16]* out)
align 16
hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: Md2Ctx), align 16
			dp = data_in
			dlen = len_in
			outp = out_in
			addr_stack @a0, frame.ctx
			invoke init
			addr_stack @a0, frame.ctx
			a1 = dp
			a2 = dlen
			invoke update
			addr_stack @a0, frame.ctx
			a1 = outp
			invoke finish
		end
		ret
	end
end
