// std/crypto/sha2_ext.asm — Layer 1: FIPS 180-4 SHA-224, SHA-512/224 & SHA-512/256
// Dependencies: std/crypto/sha256.asm, std/crypto/sha512.asm
// Zero OS, zero syscalls, zero heap, 0 bytes on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.
// Regions: rodata, text

module_version 1, 0, 0

import "std/crypto/sha256.asm" as sha256
import "std/crypto/sha512.asm" as sha512

// ============================================================================
// Constants
// ============================================================================

DIGEST_SIZE_224     = 28
DIGEST_SIZE_512_224 = 28
DIGEST_SIZE_512_256 = 32

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function init_224(ctx: *sha256.Sha256Ctx)
contract init_224
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function finish_224(ctx: *sha256.Sha256Ctx, out28: *u8)
contract finish_224
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function hash_224(data: *const u8, len: usize, out28: *u8)
contract hash_224
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// hydro: function init_512_224(ctx: *sha512.Sha512Ctx)
contract init_512_224
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function finish_512_224(ctx: *sha512.Sha512Ctx, out28: *u8)
contract finish_512_224
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 992
	stack_net 0
end

// hydro: function hash_512_224(data: *const u8, len: usize, out28: *u8)
contract hash_512_224
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// hydro: function init_512_256(ctx: *sha512.Sha512Ctx)
contract init_512_256
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function finish_512_256(ctx: *sha512.Sha512Ctx, out32: *u8)
contract finish_512_256
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 992
	stack_net 0
end

// hydro: function hash_512_256(data: *const u8, len: usize, out32: *u8)
contract hash_512_256
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// ============================================================================
// Read-Only Constants Region (FIPS 180-4 IVs)
// ============================================================================

region rodata, align=16

_iv_224:
	dword 0xc1059ed8, 0x367cd507, 0x3070dd17, 0xf70e5939
	dword 0xffc00b31, 0x68581511, 0x64f98fa7, 0xbefa4fa4
	assert $ - _iv_224 == 32

_iv_512_224:
	qword 0x8c3d37c819544da2, 0x73e1996689dcd4d6, 0x1dfab7ae32ff9c82, 0x679dd514582f9fcf
	qword 0x0f6d2b697bd44da8, 0x77e36f7304c48942, 0x3f9d85a86a1d36c8, 0x1112e6ad91d692a1
	assert $ - _iv_512_224 == 64

_iv_512_256:
	qword 0x22312194fc2bf72c, 0x9f555fa3c84c64c2, 0x2393b86b6f53b151, 0x963877195940eabd
	qword 0x96283ee2a88effe3, 0xbe5e1e2553863992, 0x2b0199fc2c85b8aa, 0x0eb72ddc81c52ca2
	assert $ - _iv_512_256 == 64

end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

align 16
init_224:
	do
		let ctx @ abi.arg0, iv_p @ abi.arg1, idx @ abi.arg2, tmp @ abi.t0
		addr.near @iv_p, _iv_224
		idx = 0
		while idx <u 8 do
			tmp = mem32[iv_p + idx * 4]
			mem32[ctx + idx * 4] = tmp
			idx += 1
		end
		tmp = 0
		mem64[ctx + sha256.Sha256Ctx.total] = tmp
		mem32[ctx + sha256.Sha256Ctx.buf_len] = tmp
		mem32[ctx + sha256.Sha256Ctx.pad0] = tmp
		ret
	end

align 16
finish_224:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let out_p @ abi.s0, idx @ abi.arg2, tmp @ abi.t0, digest_p @ abi.arg3

		frame save abi.lr, abi.s0, locals(digest: u8[32]), align 16
			out_p = out_in
			a0 := ctx_in
			addr_stack @a1, frame.digest
			invoke sha256.finish

			addr_stack @digest_p, frame.digest
			idx = 0
			while idx <u 28 do
				tmp = mem8[digest_p + idx]
				mem8[out_p + idx] = tmp
				idx += 1
			end
		end
		ret
	end

align 16
hash_224:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let data_p @ abi.s0, len_v @ abi.s1, out_p @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: sha256.Sha256Ctx), align 16
			data_p = data_in
			len_v = len_in
			out_p = out_in

			addr_stack @a0, frame.ctx
			invoke init_224

			addr_stack @a0, frame.ctx
			a1 = data_p
			a2 = len_v
			invoke sha256.update

			addr_stack @a0, frame.ctx
			a1 = out_p
			invoke finish_224
		end
		ret
	end

align 16
init_512_224:
	do
		let ctx @ abi.arg0, iv_p @ abi.arg1, idx @ abi.arg2, tmp @ abi.t0
		addr.near @iv_p, _iv_512_224
		idx = 0
		while idx <u 8 do
			tmp = mem64[iv_p + idx * 8]
			mem64[ctx + idx * 8] = tmp
			idx += 1
		end
		tmp = 0
		mem64[ctx + sha512.Sha512Ctx.count_lo] = tmp
		mem64[ctx + sha512.Sha512Ctx.count_hi] = tmp
		mem64[ctx + sha512.Sha512Ctx.buf_len] = tmp
		ret
	end

align 16
finish_512_224:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let out_p @ abi.s0, idx @ abi.arg2, tmp @ abi.t0, digest_p @ abi.arg3

		frame save abi.lr, abi.s0, locals(digest: u8[64]), align 16
			out_p = out_in
			a0 := ctx_in
			addr_stack @a1, frame.digest
			invoke sha512.finish

			addr_stack @digest_p, frame.digest
			idx = 0
			while idx <u 28 do
				tmp = mem8[digest_p + idx]
				mem8[out_p + idx] = tmp
				idx += 1
			end
		end
		ret
	end

align 16
hash_512_224:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let data_p @ abi.s0, len_v @ abi.s1, out_p @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: u8[216]), align 16
			data_p = data_in
			len_v = len_in
			out_p = out_in

			addr_stack @a0, frame.ctx
			invoke init_512_224

			addr_stack @a0, frame.ctx
			a1 = data_p
			a2 = len_v
			invoke sha512.update

			addr_stack @a0, frame.ctx
			a1 = out_p
			invoke finish_512_224
		end
		ret
	end

align 16
init_512_256:
	do
		let ctx @ abi.arg0, iv_p @ abi.arg1, idx @ abi.arg2, tmp @ abi.t0
		addr.near @iv_p, _iv_512_256
		idx = 0
		while idx <u 8 do
			tmp = mem64[iv_p + idx * 8]
			mem64[ctx + idx * 8] = tmp
			idx += 1
		end
		tmp = 0
		mem64[ctx + sha512.Sha512Ctx.count_lo] = tmp
		mem64[ctx + sha512.Sha512Ctx.count_hi] = tmp
		mem64[ctx + sha512.Sha512Ctx.buf_len] = tmp
		ret
	end

align 16
finish_512_256:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let out_p @ abi.s0, idx @ abi.arg2, tmp @ abi.t0, digest_p @ abi.arg3

		frame save abi.lr, abi.s0, locals(digest: u8[64]), align 16
			out_p = out_in
			a0 := ctx_in
			addr_stack @a1, frame.digest
			invoke sha512.finish

			addr_stack @digest_p, frame.digest
			idx = 0
			while idx <u 32 do
				tmp = mem8[digest_p + idx]
				mem8[out_p + idx] = tmp
				idx += 1
			end
		end
		ret
	end

align 16
hash_512_256:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let data_p @ abi.s0, len_v @ abi.s1, out_p @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: u8[216]), align 16
			data_p = data_in
			len_v = len_in
			out_p = out_in

			addr_stack @a0, frame.ctx
			invoke init_512_256

			addr_stack @a0, frame.ctx
			a1 = data_p
			a2 = len_v
			invoke sha512.update

			addr_stack @a0, frame.ctx
			a1 = out_p
			invoke finish_512_256
		end
		ret
	end

end
