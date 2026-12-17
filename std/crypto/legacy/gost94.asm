// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/gost94.asm — Layer 1: RFC 5831 GOST R 34.11-94 Hash Function
// Supports BOTH id-GostR3411-94-TestParamSet and id-GostR3411-94-CryptoProParamSet.
// Zero OS, zero syscalls, zero heap allocation, 0 bytes emitted on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.

module_version 1, 0, 0

DIGEST_SIZE = 32
BLOCK_SIZE = 32

struct Gost94Ctx
	h: u8[32] // +0..31    current hash state H
	sigma: u8[32] // +32..63   256-bit LE sum of message blocks
	total: u64 // +64..71   total message bytes hashed
	buf_len: u32 // +72..75   buffered bytes (0..31)
	sbox_id: u32 // +76..79   0=TestParamSet, 1=CryptoProParamSet
	buf: u8[32] // +80..111  partial 32-byte block
end
assert Gost94Ctx.SIZE == 112
assert Gost94Ctx.h == 0
assert Gost94Ctx.sigma == 32
assert Gost94Ctx.total == 64
assert Gost94Ctx.buf_len == 72
assert Gost94Ctx.sbox_id == 76
assert Gost94Ctx.buf == 80

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract _gost_enc
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _psi_n
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _add256
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _step
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

contract _init_common
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _hash_common
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function init_test(ctx: *Gost94Ctx)
contract init_test
	inputs abi.arg0
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_cryptopro(ctx: *Gost94Ctx)
contract init_cryptopro
	inputs abi.arg0
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function update(ctx: *Gost94Ctx, data: *const u8, len: usize)
contract update
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function finish(ctx: *Gost94Ctx, out: *u8)
contract finish
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function hash_test(data: *const u8, len: usize, out: *u8)
contract hash_test
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function hash_cryptopro(data: *const u8, len: usize, out: *u8)
contract hash_cryptopro
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// ============================================================================
// Read-Only S-Boxes & Constants (region rodata)
// ============================================================================
region rodata, align=16

// id-GostR3411-94-TestParamSet (RFC 5831)
align 16
_sbox_test:
	byte 4, 10, 9, 2, 13, 8, 0, 14, 6, 11, 1, 12, 7, 15, 5, 3
	byte 14, 11, 4, 12, 6, 13, 15, 10, 2, 3, 8, 1, 0, 7, 5, 9
	byte 5, 8, 1, 13, 10, 3, 4, 2, 14, 15, 12, 7, 6, 0, 9, 11
	byte 7, 13, 10, 1, 0, 8, 9, 15, 14, 4, 6, 12, 11, 2, 5, 3
	byte 6, 12, 7, 1, 5, 15, 13, 8, 4, 10, 9, 14, 0, 3, 11, 2
	byte 4, 11, 10, 0, 7, 2, 1, 13, 3, 6, 8, 5, 9, 12, 15, 14
	byte 13, 11, 4, 1, 3, 15, 5, 9, 0, 10, 14, 7, 6, 8, 2, 12
	byte 1, 15, 13, 0, 5, 7, 10, 4, 9, 2, 3, 14, 6, 11, 8, 12

	// id-GostR3411-94-CryptoProParamSet (RFC 4357 Section 11.2)
	align 16
_sbox_cryptopro:
	byte 10, 4, 5, 6, 8, 1, 3, 7, 13, 12, 14, 0, 9, 2, 11, 15
	byte 5, 15, 4, 0, 2, 13, 11, 9, 1, 7, 6, 3, 12, 14, 10, 8
	byte 7, 15, 12, 14, 9, 4, 1, 0, 3, 11, 5, 2, 6, 10, 8, 13
	byte 4, 10, 7, 12, 0, 15, 2, 8, 14, 1, 6, 5, 13, 11, 9, 3
	byte 7, 6, 4, 11, 9, 12, 2, 10, 1, 8, 0, 14, 15, 13, 3, 5
	byte 7, 6, 2, 4, 13, 9, 15, 0, 10, 1, 5, 11, 8, 14, 12, 3
	byte 13, 14, 4, 1, 7, 0, 5, 10, 3, 12, 8, 15, 6, 2, 9, 11
	byte 1, 3, 10, 9, 5, 11, 4, 15, 8, 6, 7, 14, 13, 0, 2, 12

	align 16
_c3:
	byte 0x00, 0xff, 0x00, 0xff, 0x00, 0xff, 0x00, 0xff
	byte 0xff, 0x00, 0xff, 0x00, 0xff, 0x00, 0xff, 0x00
	byte 0x00, 0xff, 0xff, 0x00, 0xff, 0x00, 0x00, 0xff
	byte 0xff, 0x00, 0x00, 0x00, 0xff, 0xff, 0x00, 0xff

end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

// _gost_enc(arg0=in8*, arg1=key32*, arg2=sbox128*, arg3=out8*)
align 16
_gost_enc:
	do
		let in_p @ abi.arg0, key_p @ abi.arg1, sbox_p @ abi.arg2, out_p @ abi.arg3
		let n1 @ abi.s0, n2 @ abi.s1, rnd @ abi.s2, acc @ abi.s3, sb_row @ abi.s4
		let cur @ abi.arg0, i_nib @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(outp: u64), align 16
			mem64[stack + frame.outp] = out_p
			n1 = mem32[in_p + 0]
			n2 = mem32[in_p + 4]

			rnd = 0
			while rnd <u 32 do
				if rnd <u 24 then
					tmp0 = rnd
					tmp0 &= 7
				else
					tmp0 = 31
					tmp0 -= rnd
				end
				cur = mem32[key_p + tmp0 * 4]
				cur += n1

				// Substitute 8 nibbles via sbox_p[0..7]
				acc = 0
				sb_row = sbox_p
				i_nib = 0
				while i_nib <u 8 do
					tmp0 = cur
					tmp0 &= 0x0f
					cur >>= 4
					tmp1 = mem8[sb_row + tmp0]
					tmp1 <<= 28
					acc >>= 4
					acc |= tmp1
					sb_row += 16
					i_nib += 1
				end

				acc = rol32(acc, 11)
				acc ~= n2
				n2 = n1
				n1 = acc
				rnd += 1
			end

			tmp0 = mem64[stack + frame.outp]
			mem32[tmp0 + 0] = n2
			mem32[tmp0 + 4] = n1
		end
		ret
	end

// _psi_n(arg0=u8[32]* buf, arg1=count)
align 16
_psi_n:
	do
		let buf_p @ abi.arg0, cnt @ abi.arg1, idx @ abi.arg2, nw @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		while cnt ~= 0 do
			nw = mem16[buf_p + 0]
			tmp0 = mem16[buf_p + 2]
			nw ~= tmp0
			tmp0 = mem16[buf_p + 4]
			nw ~= tmp0
			tmp0 = mem16[buf_p + 6]
			nw ~= tmp0
			tmp0 = mem16[buf_p + 24]
			nw ~= tmp0
			tmp0 = mem16[buf_p + 30]
			nw ~= tmp0

			idx = 0
			while idx <u 15 do
				tmp1 = buf_p
				tmp1 += 2
				tmp0 = mem16[tmp1 + idx * 2]
				mem16[buf_p + idx * 2] = tmp0
				idx += 1
			end
			mem16[buf_p + 30] = nw
			cnt -= 1
		end
		ret
	end

// _add256(arg0=u8[32]* acc, arg1=const u8[32]* blk)
align 16
_add256:
	do
		let ap @ abi.arg0, blk_p @ abi.arg1, idx @ abi.arg2, carry @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		carry = 0
		idx = 0
		while idx <u 32 do
			tmp0 = mem8[ap + idx]
			tmp1 = mem8[blk_p + idx]
			tmp0 += tmp1
			tmp0 += carry
			mem8[ap + idx] = tmp0
			carry = tmp0
			carry >>= 8
			idx += 1
		end
		ret
	end

// _step(arg0=u8[32]* H, arg1=const u8[32]* M, arg2=sbox_id 0|1)
align 16
_step:
	do
		let hp_in @ abi.arg0, mp_in @ abi.arg1, sb_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let up @ abi.s0, vp @ abi.s1, wp @ abi.s2, kp @ abi.s3, idx @ abi.s4
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(u_buf: u8[32], v_buf: u8[32], w_buf: u8[32], k_buf: u8[32], s_buf: u8[32], hp: u64, mp: u64, sbp: u64, ki: u64), align 16
			mem64[stack + frame.hp] = hp_in
			mem64[stack + frame.mp] = mp_in
			if sb_in == 0 then
				addr.near @tmp0, _sbox_test
			else
				addr.near @tmp0, _sbox_cryptopro
			end
			mem64[stack + frame.sbp] = tmp0

			addr_stack @up, frame.u_buf
			addr_stack @vp, frame.v_buf
			addr_stack @wp, frame.w_buf
			addr_stack @kp, frame.k_buf

			// U = H, V = M
			idx = 0
			while idx <u 4 do
				tmp0 = mem64[hp_in + idx * 8]
				mem64[up + idx * 8] = tmp0
				tmp0 = mem64[mp_in + idx * 8]
				mem64[vp + idx * 8] = tmp0
				idx += 1
			end

			// 4 key generations + 4 GOST 28147-89 encryptions
			idx = 0
			while idx <u 4 do
				mem64[stack + frame.ki] = idx
				if idx ~= 0 then
					// U = A(U)
					tmp0 = mem64[up + 0]
					tmp1 = mem64[up + 8]
					mem64[up + 0] = tmp1
					tmp0 ~= tmp1
					tmp1 = mem64[up + 16]
					mem64[up + 8] = tmp1
					tmp1 = mem64[up + 24]
					mem64[up + 16] = tmp1
					mem64[up + 24] = tmp0

					// If idx == 2, U ^= C3
					if idx == 2 then
						addr.near @a0, _c3
						a1 = 0
						while a1 <u 4 do
							tmp0 = mem64[up + a1 * 8]
							tmp1 = mem64[a0 + a1 * 8]
							tmp0 ~= tmp1
							mem64[up + a1 * 8] = tmp0
							a1 += 1
						end
					end

					// V = A(A(V))
					a1 = 0
					while a1 <u 2 do
						tmp0 = mem64[vp + 0]
						tmp1 = mem64[vp + 8]
						mem64[vp + 0] = tmp1
						tmp0 ~= tmp1
						tmp1 = mem64[vp + 16]
						mem64[vp + 8] = tmp1
						tmp1 = mem64[vp + 24]
						mem64[vp + 16] = tmp1
						mem64[vp + 24] = tmp0
						a1 += 1
					end
				end

				// W = U ^ V
				a1 = 0
				while a1 <u 4 do
					tmp0 = mem64[up + a1 * 8]
					tmp1 = mem64[vp + a1 * 8]
					tmp0 ~= tmp1
					mem64[wp + a1 * 8] = tmp0
					a1 += 1
				end

				// K = P(W): K[4*k + i] = W[8*i + k] for i=0..3, k=0..7
				a0 = 0
				while a0 <u 4 do
					a1 = 0
					while a1 <u 8 do
						tmp0 = a0
						tmp0 <<= 3
						tmp0 += a1
						tmp1 = mem8[wp + tmp0]
						tmp0 = a1
						tmp0 <<= 2
						tmp0 += a0
						mem8[kp + tmp0] = tmp1
						a1 += 1
					end
					a0 += 1
				end

				// S[8*idx..8*idx+7] = E(H[8*idx..8*idx+7], K)
				tmp0 = mem64[stack + frame.ki]
				tmp0 <<= 3
				a0 = mem64[stack + frame.hp]
				a0 += tmp0
				a1 = kp
				a2 = mem64[stack + frame.sbp]
				addr_stack @a3, frame.s_buf
				a3 += tmp0
				invoke _gost_enc

				idx = mem64[stack + frame.ki]
				idx += 1
			end

			// Mixing: H_new = psi^61(H ^ psi(M ^ psi^12(S)))
			addr_stack @up, frame.s_buf
			a0 = up
			a1 = 12
			invoke _psi_n

			vp = mem64[stack + frame.mp]
			idx = 0
			while idx <u 4 do
				tmp0 = mem64[up + idx * 8]
				tmp1 = mem64[vp + idx * 8]
				tmp0 ~= tmp1
				mem64[up + idx * 8] = tmp0
				idx += 1
			end

			a0 = up
			a1 = 1
			invoke _psi_n

			vp = mem64[stack + frame.hp]
			idx = 0
			while idx <u 4 do
				tmp0 = mem64[up + idx * 8]
				tmp1 = mem64[vp + idx * 8]
				tmp0 ~= tmp1
				mem64[up + idx * 8] = tmp0
				idx += 1
			end

			a0 = up
			a1 = 61
			invoke _psi_n

			// Store H_new back into H
			vp = mem64[stack + frame.hp]
			idx = 0
			while idx <u 4 do
				tmp0 = mem64[up + idx * 8]
				mem64[vp + idx * 8] = tmp0
				idx += 1
			end
		end
		ret
	end

// _init_common(arg0=Gost94Ctx*, arg1=sbox_id 0|1)
align 16
_init_common:
	do
		let ctx @ abi.arg0, sb_in @ abi.arg1, idx @ abi.arg2, zero @ abi.t0
		zero = 0
		idx = 0
		while idx <u 14 do
			mem64[ctx + idx * 8] = zero
			idx += 1
		end
		mem32[ctx + Gost94Ctx.sbox_id] = sb_in
		ret
	end

align 16
init_test:
	do
		let a1 @ abi.arg1
		a1 = 0
		tail_invoke _init_common
	end

align 16
init_cryptopro:
	do
		let a1 @ abi.arg1
		a1 = 1
		tail_invoke _init_common
	end

// update(arg0=Gost94Ctx*, arg1=const u8* data, arg2=usize len)
align 16
update:
	do
		let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dst_p @ abi.arg3, take @ abi.arg2, idx @ abi.arg0
		let tmp0 @ abi.t0
		let ctx @ abi.s0, src @ abi.s1, rem @ abi.s2, blen @ abi.s3

		if len_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = ctx_in
			src = data_in
			rem = len_in

			tmp0 = mem64[ctx + Gost94Ctx.total]
			tmp0 += rem
			mem64[ctx + Gost94Ctx.total] = tmp0

			blen = mem32[ctx + Gost94Ctx.buf_len]
			if blen ~= 0 then
				take = 32
				take -= blen
				if rem <u take then
					take = rem
				end
				dst_p = ctx
				dst_p += Gost94Ctx.buf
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
				if blen == 32 then
					a0 = ctx
					a0 += Gost94Ctx.sigma
					a1 = ctx
					a1 += Gost94Ctx.buf
					invoke _add256

					a0 = ctx
					a1 = ctx
					a1 += Gost94Ctx.buf
					a2 = mem32[ctx + Gost94Ctx.sbox_id]
					invoke _step
					blen = 0
				end
			end

			while rem >=u 32 do
				a0 = ctx
				a0 += Gost94Ctx.sigma
				a1 = src
				invoke _add256

				a0 = ctx
				a1 = src
				a2 = mem32[ctx + Gost94Ctx.sbox_id]
				invoke _step

				src += 32
				rem -= 32
			end

			if rem ~= 0 then
				dst_p = ctx
				dst_p += Gost94Ctx.buf
				idx = 0
				while idx <u rem do
					tmp0 = mem8[src + idx]
					mem8[dst_p + idx] = tmp0
					idx += 1
				end
				blen = rem
			end

			mem32[ctx + Gost94Ctx.buf_len] = blen
		end
		ret
	end

// finish(arg0=Gost94Ctx*, arg1=u8[32]* out)
align 16
finish:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, buf_p @ abi.arg3
		let ctx @ abi.s0, outp @ abi.s1, idx @ abi.s2, lp @ abi.s3
		let tmp0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(l_blk: u8[32]), align 16
			ctx = ctx_in
			outp = out_in

			idx = mem32[ctx + Gost94Ctx.buf_len]
			if idx ~= 0 then
				buf_p = ctx
				buf_p += Gost94Ctx.buf
				while idx <u 32 do
					tmp0 = 0
					mem8[buf_p + idx] = tmp0
					idx += 1
				end
				a0 = ctx
				a0 += Gost94Ctx.sigma
				a1 = ctx
				a1 += Gost94Ctx.buf
				invoke _add256

				a0 = ctx
				a1 = ctx
				a1 += Gost94Ctx.buf
				a2 = mem32[ctx + Gost94Ctx.sbox_id]
				invoke _step
			end

			// L = total * 8 as 256-bit LE integer
			addr_stack @lp, frame.l_blk
			tmp0 = mem64[ctx + Gost94Ctx.total]
			tmp0 <<= 3
			mem64[lp + 0] = tmp0
			tmp0 = 0
			mem64[lp + 8] = tmp0
			mem64[lp + 16] = tmp0
			mem64[lp + 24] = tmp0

			a0 = ctx
			a1 = lp
			a2 = mem32[ctx + Gost94Ctx.sbox_id]
			invoke _step

			a0 = ctx
			a1 = ctx
			a1 += Gost94Ctx.sigma
			a2 = mem32[ctx + Gost94Ctx.sbox_id]
			invoke _step

			idx = 0
			while idx <u 4 do
				tmp0 = mem64[ctx + idx * 8]
				mem64[outp + idx * 8] = tmp0
				idx += 1
			end
		end
		ret
	end

// _hash_common(arg0=data, arg1=len, arg2=out, arg3=sbox_id 0|1)
align 16
_hash_common:
	do
		let dp_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, sb_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2, sb @ abi.s3, ctxp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[112]), align 16
			dp = dp_in
			dlen = len_in
			outp = out_in
			sb = sb_in
			addr_stack @ctxp, frame.ctx

			a0 = ctxp
			a1 = sb
			invoke _init_common

			a0 = ctxp
			a1 = dp
			a2 = dlen
			invoke update

			a0 = ctxp
			a1 = outp
			invoke finish
		end
		ret
	end

align 16
hash_test:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke _hash_common
	end

align 16
hash_cryptopro:
	do
		let a3 @ abi.arg3
		a3 = 1
		tail_invoke _hash_common
	end

end
