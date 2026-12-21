// std/crypto/aes_gcm.asm — Layer 1: Dual-Arch FIPS 197 AES-128/AES-256 & NIST SP 800-38D GCM AEAD
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. 100% pure portable `do ... end` (only PC-relative `addr` uses arch arms).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

module_version 1, 0, 0

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================
AES128_KEY_SIZE = 16
AES256_KEY_SIZE = 32
AES_BLOCK_SIZE  = 16
NONCE_SIZE      = 12
TAG_SIZE        = 16

struct AesGcmParams, layout=c
	key:     u64                // +0   *const u8 (16 bytes for AES-128, 32 bytes for AES-256)
	nonce:   u64                // +8   *const u8 (12 bytes)
	aad:     u64                // +16  *const u8 (aad_len bytes)
	aad_len: u64                // +24  usize
	src:     u64                // +32  *const u8 (len bytes)
	dst:     u64                // +40  *u8 (len bytes)
	len:     u64                // +48  usize
	tag:     u64                // +56  *u8 / *const u8 (16 bytes)
end
assert AesGcmParams.SIZE == 64
assert AesGcmParams.key == 0
assert AesGcmParams.nonce == 8
assert AesGcmParams.aad == 16
assert AesGcmParams.aad_len == 24
assert AesGcmParams.src == 32
assert AesGcmParams.dst == 40
assert AesGcmParams.len == 48
assert AesGcmParams.tag == 56

struct AesCtx, layout=c
	rk:     u32[60]             // +0..239   expanded round keys (44 words AES-128, 60 words AES-256)
	rounds: u64                 // +240..247 10 for AES-128, 14 for AES-256
end
assert AesCtx.SIZE == 248
assert AesCtx.rk == 0
assert AesCtx.rounds == 240

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// prove: secret_mem abi.arg0
contract _aes_sub_bytes
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// prove: secret abi.arg0
contract aes_sub_word
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 176
	stack_net 0
end

// hydro: function init_128(ctx: *AesCtx, key16: *const u8)
contract init_128
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function init_256(ctx: *AesCtx, key32: *const u8)
contract init_256
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function encrypt_block(ctx: *const AesCtx, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg1
// hydro: function ghash_mul(x16: *u8, h16: *const u8)
contract ghash_mul
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract gcm_gctr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 336
	stack_net 0
end

contract gcm_ghash_update
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract gcm_compute_tag
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 368
	stack_net 0
end

contract gcm_seal_ctx
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

contract gcm_open_ctx
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function seal_128(params: *const AesGcmParams): bool
contract seal_128
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// hydro: function open_128(params: *const AesGcmParams): bool
contract open_128
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 784
	stack_net 0
end

// hydro: function seal_256(params: *const AesGcmParams): bool
contract seal_256
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// hydro: function open_256(params: *const AesGcmParams): bool
contract open_256
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 784
	stack_net 0
end

// ============================================================================
// Read-Only Constants Region (FIPS 197 Rcon — zero S-box tables!)
// ============================================================================
region rodata, align=16

aes_rcon:
	byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36
	assert $ - aes_rcon == 10

end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- Internal: _aes_sub_bytes(st_p: *u8) ----
// 100% constant-time leaf bitsliced 16-byte AES forward SubBytes (Boyar-Peralta GF(2^8), zero tables).
align 4
_aes_sub_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let st_s @ abi.s0, p_ptr @ abi.s1, q_ptr @ abi.s2, prod_p @ abi.s3, d_p @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p: u16[8], q: u16[8], prod: u16[4], d: u16[4], tw: u16[2]), align 16
			st_s := a0
			addr_stack @p_ptr, frame.p
			addr_stack @q_ptr, frame.q
			addr_stack @prod_p, frame.prod
			addr_stack @d_p, frame.d

			// Zero bit-planes p[0..7]
			t0 = 0
			mem64[p_ptr + 0] = t0
			mem64[p_ptr + 8] = t0

			// Bitslice st[15..0] -> p[0..7] (byte 0 in bit 0, byte 15 in bit 15)
			a0 = 16
			while a0 >u 0 do
				a0 -= 1
				a1 = mem8[st_s + a0]

				t0 = mem16[p_ptr + 0]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 0] = t0
				a1 >>= 1

				t0 = mem16[p_ptr + 2]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 2] = t0
				a1 >>= 1

				t0 = mem16[p_ptr + 4]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 4] = t0
				a1 >>= 1

				t0 = mem16[p_ptr + 6]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 6] = t0
				a1 >>= 1

				t0 = mem16[p_ptr + 8]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 8] = t0
				a1 >>= 1

				t0 = mem16[p_ptr + 10]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 10] = t0
				a1 >>= 1

				t0 = mem16[p_ptr + 12]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 12] = t0
				a1 >>= 1

				t0 = mem16[p_ptr + 14]
				t0 <<= 1
				t1 = a1
				t1 &= 1
				t0 |= t1
				mem16[p_ptr + 14] = t0
			end

			// AES Forward Top Linear Transform U: p[0..7] -> q[0..7]
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 0] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			mem16[q_ptr + 2] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			mem16[q_ptr + 4] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 4]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 6] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 4]
			t0 ^= t1
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			mem16[q_ptr + 8] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			mem16[q_ptr + 10] = t0

			t0 = mem16[p_ptr + 0]
			mem16[q_ptr + 12] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 14] = t0

			// Boyar-Peralta GF(((2^2)^2)^2) normal-basis inversion: q[0..7] -> p[0..7]
			// 1. prod = ah * al (ah = q[4..7], al = q[0..3])
			a0 = mem16[q_ptr + 14]
			t0 = mem16[q_ptr + 10]
			a0 ^= t0
			a1 = mem16[q_ptr + 12]
			t0 = mem16[q_ptr + 8]
			a1 ^= t0
			a2 = mem16[q_ptr + 6]
			t0 = mem16[q_ptr + 2]
			a2 ^= t0
			a3 = mem16[q_ptr + 4]
			t0 = mem16[q_ptr + 0]
			a3 ^= t0
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a1 &= a3
			a1 ^= t0
			mem16[stack + frame.tw + 2] = a1
			a0 ^= a1
			mem16[stack + frame.tw + 0] = a0

			a0 = mem16[q_ptr + 14]
			a1 = mem16[q_ptr + 12]
			a2 = mem16[q_ptr + 6]
			a3 = mem16[q_ptr + 4]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			t1 = mem16[stack + frame.tw + 2]
			a0 ^= t1
			mem16[prod_p + 6] = a0
			a1 &= a3
			a1 ^= t0
			t1 = mem16[stack + frame.tw + 0]
			a1 ^= t1
			mem16[prod_p + 4] = a1

			a0 = mem16[q_ptr + 10]
			a1 = mem16[q_ptr + 8]
			a2 = mem16[q_ptr + 2]
			a3 = mem16[q_ptr + 0]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			t1 = mem16[stack + frame.tw + 2]
			a0 ^= t1
			mem16[prod_p + 2] = a0
			a1 &= a3
			a1 ^= t0
			t1 = mem16[stack + frame.tw + 0]
			a1 ^= t1
			mem16[prod_p + 0] = a1

			// 2. s = ah ^ al; prod ^= s^2 * nu (nu = (0,0,0,1))
			a0 = mem16[q_ptr + 8]
			t0 = mem16[q_ptr + 0]
			a0 ^= t0
			a1 = mem16[q_ptr + 10]
			t0 = mem16[q_ptr + 2]
			a1 ^= t0
			a2 = mem16[q_ptr + 12]
			t0 = mem16[q_ptr + 4]
			a2 ^= t0
			a3 = mem16[q_ptr + 14]
			t0 = mem16[q_ptr + 6]
			a3 ^= t0

			t0 = mem16[prod_p + 0]
			t0 ^= a0
			mem16[prod_p + 0] = t0

			t0 = mem16[prod_p + 2]
			t0 ^= a1
			t0 ^= a0
			mem16[prod_p + 2] = t0

			t0 = mem16[prod_p + 4]
			t0 ^= a3
			t0 ^= a1
			mem16[prod_p + 4] = t0

			t0 = mem16[prod_p + 6]
			t0 ^= a2
			t0 ^= a0
			mem16[prod_p + 6] = t0

			// 3. d = gf16_inv(prod)
			a0 = mem16[prod_p + 6]
			a1 = mem16[prod_p + 4]
			a2 = mem16[prod_p + 2]
			a3 = mem16[prod_p + 0]

			t0 = a0
			t0 ^= a2
			mem16[d_p + 4] = t0
			t1 = a1
			t1 ^= a3
			t1 ^= t0
			mem16[d_p + 0] = t1

			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a1 &= a3
			a1 ^= t0

			t0 = mem16[d_p + 0]
			a1 ^= t0
			mem16[d_p + 0] = a1
			t0 = mem16[d_p + 4]
			a0 ^= t0
			mem16[d_p + 4] = a0

			a0 = mem16[d_p + 0]
			a1 = mem16[d_p + 4]
			a2 = mem16[prod_p + 2]
			a3 = mem16[prod_p + 0]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			mem16[d_p + 6] = a0
			a1 &= a3
			a1 ^= t0
			mem16[p_ptr + 0] = a1

			a0 = mem16[d_p + 0]
			a1 = mem16[d_p + 4]
			a2 = mem16[prod_p + 6]
			a3 = mem16[prod_p + 4]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			mem16[d_p + 2] = a0
			a1 &= a3
			a1 ^= t0
			mem16[d_p + 0] = a1
			t0 = mem16[p_ptr + 0]
			mem16[d_p + 4] = t0

			// 4. p[4..7] = d * al (al = q[0..3])
			a0 = mem16[d_p + 6]
			t0 = mem16[d_p + 2]
			a0 ^= t0
			a1 = mem16[d_p + 4]
			t0 = mem16[d_p + 0]
			a1 ^= t0
			a2 = mem16[q_ptr + 6]
			t0 = mem16[q_ptr + 2]
			a2 ^= t0
			a3 = mem16[q_ptr + 4]
			t0 = mem16[q_ptr + 0]
			a3 ^= t0
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a1 &= a3
			a1 ^= t0
			mem16[stack + frame.tw + 2] = a1
			a0 ^= a1
			mem16[stack + frame.tw + 0] = a0

			a0 = mem16[d_p + 6]
			a1 = mem16[d_p + 4]
			a2 = mem16[q_ptr + 6]
			a3 = mem16[q_ptr + 4]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			t1 = mem16[stack + frame.tw + 2]
			a0 ^= t1
			mem16[p_ptr + 14] = a0
			a1 &= a3
			a1 ^= t0
			t1 = mem16[stack + frame.tw + 0]
			a1 ^= t1
			mem16[p_ptr + 12] = a1

			a0 = mem16[d_p + 2]
			a1 = mem16[d_p + 0]
			a2 = mem16[q_ptr + 2]
			a3 = mem16[q_ptr + 0]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			t1 = mem16[stack + frame.tw + 2]
			a0 ^= t1
			mem16[p_ptr + 10] = a0
			a1 &= a3
			a1 ^= t0
			t1 = mem16[stack + frame.tw + 0]
			a1 ^= t1
			mem16[p_ptr + 8] = a1

			// 5. p[0..3] = d * ah (ah = q[4..7])
			a0 = mem16[d_p + 6]
			t0 = mem16[d_p + 2]
			a0 ^= t0
			a1 = mem16[d_p + 4]
			t0 = mem16[d_p + 0]
			a1 ^= t0
			a2 = mem16[q_ptr + 14]
			t0 = mem16[q_ptr + 10]
			a2 ^= t0
			a3 = mem16[q_ptr + 12]
			t0 = mem16[q_ptr + 8]
			a3 ^= t0
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			a1 &= a3
			a1 ^= t0
			mem16[stack + frame.tw + 2] = a1
			a0 ^= a1
			mem16[stack + frame.tw + 0] = a0

			a0 = mem16[d_p + 6]
			a1 = mem16[d_p + 4]
			a2 = mem16[q_ptr + 14]
			a3 = mem16[q_ptr + 12]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			t1 = mem16[stack + frame.tw + 2]
			a0 ^= t1
			mem16[p_ptr + 6] = a0
			a1 &= a3
			a1 ^= t0
			t1 = mem16[stack + frame.tw + 0]
			a1 ^= t1
			mem16[p_ptr + 4] = a1

			a0 = mem16[d_p + 2]
			a1 = mem16[d_p + 0]
			a2 = mem16[q_ptr + 10]
			a3 = mem16[q_ptr + 8]
			t0 = a0
			t0 ^= a1
			t1 = a2
			t1 ^= a3
			t0 &= t1
			a0 &= a2
			a0 ^= t0
			t1 = mem16[stack + frame.tw + 2]
			a0 ^= t1
			mem16[p_ptr + 2] = a0
			a1 &= a3
			a1 ^= t0
			t1 = mem16[stack + frame.tw + 0]
			a1 ^= t1
			mem16[p_ptr + 0] = a1

			// AES Forward Bottom Linear Transform B_fwd ^ 0x63: p[0..7] -> q[0..7]
			a3 = 0xffff
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 4]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 0] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 2] = t0

			t0 = mem16[p_ptr + 2]
			t1 = mem16[p_ptr + 4]
			t0 ^= t1
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 4] = t0

			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 4]
			t0 ^= t1
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 6] = t0

			t0 = mem16[p_ptr + 2]
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 8] = t0

			t0 = mem16[p_ptr + 4]
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 10] = t0

			t0 = mem16[p_ptr + 6]
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 12] = t0

			t0 = mem16[p_ptr + 2]
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 14] = t0

			// Un-bitslice q[0..7] -> st[0..15]
			a0 = 0
			while a0 <u 16 do
				a1 = 0

				t0 = mem16[q_ptr + 14]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 14] = t0

				t0 = mem16[q_ptr + 12]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 12] = t0

				t0 = mem16[q_ptr + 10]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 10] = t0

				t0 = mem16[q_ptr + 8]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 8] = t0

				t0 = mem16[q_ptr + 6]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 6] = t0

				t0 = mem16[q_ptr + 4]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 4] = t0

				t0 = mem16[q_ptr + 2]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 2] = t0

				t0 = mem16[q_ptr + 0]
				t1 = t0
				t1 &= 1
				a1 <<= 1
				a1 |= t1
				t0 >>= 1
				mem16[q_ptr + 0] = t0

				mem8[st_s + a0] = a1
				a0 += 1
			end

			// Zero all stack locals (p, q, prod, d, tw)
			t0 = 0
			mem64[p_ptr + 0] = t0
			mem64[p_ptr + 8] = t0
			mem64[q_ptr + 0] = t0
			mem64[q_ptr + 8] = t0
			mem64[prod_p + 0] = t0
			mem64[d_p + 0] = t0
			mem32[stack + frame.tw] = t0:32
		end
		ret
	end

// ---- Internal: aes_sub_word(w: u32) -> u32 ----
// Constant-time bitsliced SubWord via _aes_sub_bytes (zero tables, zeros stack buffer).
align 4
aes_sub_word:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let buf_p @ abi.s0
		frame save abi.lr, abi.s0, locals(tmp: u8[16]), align 16
			addr_stack @buf_p, frame.tmp
			t0 = 0
			mem64[buf_p + 0] = t0
			mem64[buf_p + 8] = t0

			t0:32 := a0:32
			t0:32 >>= 24
			mem8[buf_p + 0] = t0
			t0:32 := a0:32
			t0:32 >>= 16
			mem8[buf_p + 1] = t0
			t0:32 := a0:32
			t0:32 >>= 8
			mem8[buf_p + 2] = t0
			mem8[buf_p + 3] = a0

			a0 = buf_p
			invoke _aes_sub_bytes

			t0 = mem8[buf_p + 0]
			t0:32 <<= 24
			t1 = mem8[buf_p + 1]
			t1:32 <<= 16
			t0:32 |= t1:32
			t1 = mem8[buf_p + 2]
			t1:32 <<= 8
			t0:32 |= t1:32
			t1 = mem8[buf_p + 3]
			t0:32 |= t1:32

			// Zero stack local tmp
			t1 = 0
			mem64[buf_p + 0] = t1
			mem64[buf_p + 8] = t1

			rv:32 := t0:32
		end
		ret
	end

// ---- FIPS 197 §5.2: init_128(ctx: *AesCtx, key16: *const u8) ----
align 4
init_128:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx_s @ abi.s0, rcon_s @ abi.s1, i_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx_s = a0
			addr @rcon_s, aes_rcon

			t0 = 10
			mem64[ctx_s + AesCtx.rounds] = t0

			// Load initial 4 big-endian u32 words from key16
			i_s = 0
			while i_s <u 4 do
				a2 = i_s
				a2 <<= 2
				a3 = mem8[a1 + a2]
				a3:32 <<= 24
				a0 = a2
				a0 += 1
				t0 = mem8[a1 + a0]
				t0:32 <<= 16
				a3:32 |= t0:32
				a0 += 1
				t0 = mem8[a1 + a0]
				t0:32 <<= 8
				a3:32 |= t0:32
				a0 += 1
				t0 = mem8[a1 + a0]
				a3:32 |= t0:32
				mem32[ctx_s + i_s * 4] = a3:32
				i_s += 1
			end

			// Expand w[4..43]
			while i_s <u 44 do
				a2 = i_s
				a2 -= 1
				a3 = mem32[ctx_s + a2 * 4]

				t0 = i_s
				t0 &= 3
				if t0 == 0 then
					// RotWord(a3)
					t1:32 = a3:32
					a3:32 <<= 8
					t1:32 >>= 24
					a3:32 |= t1:32

					// SubWord
					a0:32 = a3:32
					invoke aes_sub_word
					a3:32 = rv:32

					// XOR Rcon[i/4 - 1] << 24
					a0 = i_s
					a0 >>= 2
					a0 -= 1
					t0 = mem8[rcon_s + a0]
					t0:32 <<= 24
					a3:32 ~= t0:32
				end

				a2 = i_s
				a2 -= 4
				t0 = mem32[ctx_s + a2 * 4]
				a3:32 ~= t0:32
				mem32[ctx_s + i_s * 4] = a3:32
				i_s += 1
			end
		end
		ret
	end

// ---- FIPS 197 §5.2: init_256(ctx: *AesCtx, key32: *const u8) ----
align 4
init_256:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx_s @ abi.s0, rcon_s @ abi.s1, i_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ctx_s = a0
			addr @rcon_s, aes_rcon

			t0 = 14
			mem64[ctx_s + AesCtx.rounds] = t0

			// Load initial 8 big-endian u32 words from key32
			i_s = 0
			while i_s <u 8 do
				a2 = i_s
				a2 <<= 2
				a3 = mem8[a1 + a2]
				a3:32 <<= 24
				a0 = a2
				a0 += 1
				t0 = mem8[a1 + a0]
				t0:32 <<= 16
				a3:32 |= t0:32
				a0 += 1
				t0 = mem8[a1 + a0]
				t0:32 <<= 8
				a3:32 |= t0:32
				a0 += 1
				t0 = mem8[a1 + a0]
				a3:32 |= t0:32
				mem32[ctx_s + i_s * 4] = a3:32
				i_s += 1
			end

			// Expand w[8..59]
			while i_s <u 60 do
				a2 = i_s
				a2 -= 1
				a3 = mem32[ctx_s + a2 * 4]

				t0 = i_s
				t0 &= 7
				if t0 == 0 then
					// RotWord(a3)
					t1:32 = a3:32
					a3:32 <<= 8
					t1:32 >>= 24
					a3:32 |= t1:32

					// SubWord
					a0:32 = a3:32
					invoke aes_sub_word
					a3:32 = rv:32

					// XOR Rcon[i/8 - 1] << 24
					a0 = i_s
					a0 >>= 3
					a0 -= 1
					t0 = mem8[rcon_s + a0]
					t0:32 <<= 24
					a3:32 ~= t0:32
				else
					if t0 == 4 then
						a0:32 = a3:32
						invoke aes_sub_word
						a3:32 = rv:32
					end
				end

				a2 = i_s
				a2 -= 8
				t0 = mem32[ctx_s + a2 * 4]
				a3:32 ~= t0:32
				mem32[ctx_s + i_s * 4] = a3:32
				i_s += 1
			end
		end
		ret
	end

// ---- FIPS 197 §5.1: encrypt_block(ctx: *const AesCtx, in16: *const u8, out16: *u8) ----
// In-place safe (in16 == out16).
align 4
encrypt_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx_s @ abi.s0, out_s @ abi.s1, st_p @ abi.s2, r_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u8[16], b3_s: u8, tt_s: u8), align 16
			ctx_s = a0
			out_s = a2
			addr_stack @st_p, frame.st

			// Copy in16 -> st[0..15]
			t0 = mem64[a1 + 0]
			mem64[st_p + 0] = t0
			t0 = mem64[a1 + 8]
			mem64[st_p + 8] = t0

			// Initial AddRoundKey (round 0)
			a3 = 0
			while a3 <u 4 do
				a0 = mem32[ctx_s + a3 * 4]
				a1 = a3
				a1 <<= 2

				t0 = a0
				t0 >>= 24
				t1 = mem8[st_p + a1]
				t1 ~= t0
				mem8[st_p + a1] = t1

				a1 += 1
				t0 = a0
				t0 >>= 16
				t0 &= 0xff
				t1 = mem8[st_p + a1]
				t1 ~= t0
				mem8[st_p + a1] = t1

				a1 += 1
				t0 = a0
				t0 >>= 8
				t0 &= 0xff
				t1 = mem8[st_p + a1]
				t1 ~= t0
				mem8[st_p + a1] = t1

				a1 += 1
				t0 = a0
				t0 &= 0xff
				t1 = mem8[st_p + a1]
				t1 ~= t0
				mem8[st_p + a1] = t1

				a3 += 1
			end

			// Rounds 1 .. rounds
			r_s = 1
			t0 = mem64[ctx_s + AesCtx.rounds]
			while r_s <=u t0 do
				// SubBytes (constant-time bitsliced Boyar-Peralta)
				a0 = st_p
				invoke _aes_sub_bytes

				// ShiftRows
				// Row 1: (1, 5, 9, 13) <- (5, 9, 13, 1)
				t0 = mem8[st_p + 1]
				t1 = mem8[st_p + 5]
				mem8[st_p + 1] = t1
				t1 = mem8[st_p + 9]
				mem8[st_p + 5] = t1
				t1 = mem8[st_p + 13]
				mem8[st_p + 9] = t1
				mem8[st_p + 13] = t0

				// Row 2: (2, 6, 10, 14) <- (10, 14, 2, 6)
				t0 = mem8[st_p + 2]
				t1 = mem8[st_p + 10]
				mem8[st_p + 2] = t1
				mem8[st_p + 10] = t0
				t0 = mem8[st_p + 6]
				t1 = mem8[st_p + 14]
				mem8[st_p + 6] = t1
				mem8[st_p + 14] = t0

				// Row 3: (3, 7, 11, 15) <- (15, 3, 7, 11)
				t0 = mem8[st_p + 15]
				t1 = mem8[st_p + 11]
				mem8[st_p + 15] = t1
				t1 = mem8[st_p + 7]
				mem8[st_p + 11] = t1
				t1 = mem8[st_p + 3]
				mem8[st_p + 7] = t1
				mem8[st_p + 3] = t0

				// MixColumns (all rounds except final round)
				t0 = mem64[ctx_s + AesCtx.rounds]
				if r_s <u t0 then
					a0 = 0
					while a0 <u 16 do
						a1 = mem8[st_p + a0]
						t0 = a0
						t0 += 1
						a2 = mem8[st_p + t0]
						t0 += 1
						a3 = mem8[st_p + t0]
						t0 += 1
						t1 = mem8[st_p + t0]
						mem8[stack + frame.b3_s] = t1

						// tt = a1 ^ a2 ^ a3 ^ b3
						t0 = a1
						t0 ~= a2
						t0 ~= a3
						t0 ~= t1
						mem8[stack + frame.tt_s] = t0

						// st[a0 + 0] = a1 ^ tt ^ xtime(a1 ^ a2)
						t0 = a1
						t0 ~= a2
						t1 = t0
						t1 >>= 7
						t0 <<= 1
						t0 &= 0xff
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t1 <<= 2
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t0 ~= a1
						t1 = mem8[stack + frame.tt_s]
						t0 ~= t1
						mem8[st_p + a0] = t0

						// st[a0 + 1] = a2 ^ tt ^ xtime(a2 ^ a3)
						t0 = a2
						t0 ~= a3
						t1 = t0
						t1 >>= 7
						t0 <<= 1
						t0 &= 0xff
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t1 <<= 2
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t0 ~= a2
						t1 = mem8[stack + frame.tt_s]
						t0 ~= t1
						t1 = a0
						t1 += 1
						mem8[st_p + t1] = t0

						// st[a0 + 2] = a3 ^ tt ^ xtime(a3 ^ b3)
						t0 = mem8[stack + frame.b3_s]
						t0 ~= a3
						t1 = t0
						t1 >>= 7
						t0 <<= 1
						t0 &= 0xff
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t1 <<= 2
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t0 ~= a3
						t1 = mem8[stack + frame.tt_s]
						t0 ~= t1
						t1 = a0
						t1 += 2
						mem8[st_p + t1] = t0

						// st[a0 + 3] = b3 ^ tt ^ xtime(b3 ^ a1)
						a3 = mem8[stack + frame.b3_s]
						t0 = a3
						t0 ~= a1
						t1 = t0
						t1 >>= 7
						t0 <<= 1
						t0 &= 0xff
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t1 <<= 2
						t0 ~= t1
						t1 <<= 1
						t0 ~= t1
						t0 ~= a3
						t1 = mem8[stack + frame.tt_s]
						t0 ~= t1
						t1 = a0
						t1 += 3
						mem8[st_p + t1] = t0

						a0 += 4
					end
				end

				// AddRoundKey (round r_s)
				a2 = r_s
				a2 <<= 4
				a2 += ctx_s
				a3 = 0
				while a3 <u 4 do
					a0 = mem32[a2 + a3 * 4]
					a1 = a3
					a1 <<= 2

					t0 = a0
					t0 >>= 24
					t1 = mem8[st_p + a1]
					t1 ~= t0
					mem8[st_p + a1] = t1

					a1 += 1
					t0 = a0
					t0 >>= 16
					t0 &= 0xff
					t1 = mem8[st_p + a1]
					t1 ~= t0
					mem8[st_p + a1] = t1

					a1 += 1
					t0 = a0
					t0 >>= 8
					t0 &= 0xff
					t1 = mem8[st_p + a1]
					t1 ~= t0
					mem8[st_p + a1] = t1

					a1 += 1
					t0 = a0
					t0 &= 0xff
					t1 = mem8[st_p + a1]
					t1 ~= t0
					mem8[st_p + a1] = t1

					a3 += 1
				end

				r_s += 1
				t0 = mem64[ctx_s + AesCtx.rounds]
			end

			// Copy st[0..15] -> out16 and scrub all stack locals (st, b3_s, tt_s)
			t0 = mem64[st_p + 0]
			mem64[out_s + 0] = t0
			t0 = mem64[st_p + 8]
			mem64[out_s + 8] = t0

			t0 = 0
			mem64[st_p + 0] = t0
			mem64[st_p + 8] = t0
			mem8[stack + frame.b3_s] = t0
			mem8[stack + frame.tt_s] = t0
		end
		ret
	end

// ---- NIST SP 800-38D §6.3: ghash_mul(x16: *u8, h16: *const u8) ----
// Branchless constant-time GF(2^128) multiplication mod x^128 + x^7 + x^2 + x + 1.
align 4
ghash_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let xh @ abi.arg2, xl @ abi.arg3, cnt @ abi.arg0, mask @ abi.t1
		let t0 @ abi.t0, t1 @ abi.t1
		let xptr @ abi.s0, zh @ abi.s1, zl @ abi.s2
		let vh @ abi.s3, vl @ abi.s4, rpoly @ abi.arg1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			xptr = a0

			// Load X = be64(x16[0..7]) || be64(x16[8..15])
			xh = 0
			cnt = 0
			while cnt <u 8 do
				xh <<= 8
				t0 = mem8[xptr + cnt]
				xh |= t0
				cnt += 1
			end
			xl = 0
			while cnt <u 16 do
				xl <<= 8
				t0 = mem8[xptr + cnt]
				xl |= t0
				cnt += 1
			end

			// Load V = H = be64(h16[0..7]) || be64(h16[8..15])
			vh = 0
			cnt = 0
			while cnt <u 8 do
				vh <<= 8
				t0 = mem8[a1 + cnt]
				vh |= t0
				cnt += 1
			end
			vl = 0
			while cnt <u 16 do
				vl <<= 8
				t0 = mem8[a1 + cnt]
				vl |= t0
				cnt += 1
			end

			zh = 0
			zl = 0
			rpoly = 0xe1
			rpoly <<= 56

			// Bits 0..63 (from xh, MSB-first)
			cnt = 64
			while cnt ~= 0 do
				mask = xh
				mask >>>= 63
				t0 = vh
				t0 &= mask
				zh ~= t0
				t0 = vl
				t0 &= mask
				zl ~= t0
				xh <<= 1

				t0 = vl
				t0 &= 1
				t0 = -t0
				t0 &= rpoly

				t1 = vh
				t1 &= 1
				t1 <<= 63
				vl >>= 1
				vl |= t1
				vh >>= 1
				vh ~= t0

				cnt -= 1
			end

			// Bits 64..127 (from xl, MSB-first)
			cnt = 64
			while cnt ~= 0 do
				mask = xl
				mask >>>= 63
				t0 = vh
				t0 &= mask
				zh ~= t0
				t0 = vl
				t0 &= mask
				zl ~= t0
				xl <<= 1

				t0 = vl
				t0 &= 1
				t0 = -t0
				t0 &= rpoly

				t1 = vh
				t1 &= 1
				t1 <<= 63
				vl >>= 1
				vl |= t1
				vh >>= 1
				vh ~= t0

				cnt -= 1
			end

			// Store Z big-endian back to x16[0..15]
			cnt = 8
			while cnt ~= 0 do
				cnt -= 1
				mem8[xptr + cnt] = zh
				zh >>= 8
			end
			cnt = 16
			while cnt >u 8 do
				cnt -= 1
				mem8[xptr + cnt] = zl
				zl >>= 8
			end
		end
		ret
	end

// ---- Internal: gcm_gctr(ctx, icb16, params) ----
// NIST SP 800-38D §6.5 GCTR mode (in-place safe src == dst).
align 4
gcm_gctr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx_s @ abi.s0, src_s @ abi.s1, dst_s @ abi.s2, rem_s @ abi.s3, cb_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cb: u8[16], ks: u8[16]), align 16
			ctx_s = a0
			src_s = mem64[a2 + AesGcmParams.src]
			dst_s = mem64[a2 + AesGcmParams.dst]
			rem_s = mem64[a2 + AesGcmParams.len]
			addr_stack @cb_p, frame.cb

			// Copy icb16 -> cb
			t0 = mem64[a1 + 0]
			mem64[cb_p + 0] = t0
			t0 = mem64[a1 + 8]
			mem64[cb_p + 8] = t0

			while rem_s ~= 0 do
				a0 = ctx_s
				a1 = cb_p
				addr_stack @a2, frame.ks
				invoke encrypt_block

				// inc32(cb): increment big-endian u32 at cb[12..15]
				t0 = mem8[cb_p + 12]
				t0:32 <<= 24
				t1 = mem8[cb_p + 13]
				t1:32 <<= 16
				t0:32 |= t1:32
				t1 = mem8[cb_p + 14]
				t1:32 <<= 8
				t0:32 |= t1:32
				t1 = mem8[cb_p + 15]
				t0:32 |= t1:32
				t0:32 += 1
				mem8[cb_p + 15] = t0
				t0:32 >>= 8
				mem8[cb_p + 14] = t0
				t0:32 >>= 8
				mem8[cb_p + 13] = t0
				t0:32 >>= 8
				mem8[cb_p + 12] = t0

				// chunk = min(rem_s, 16)
				a0 = rem_s
				if a0 >u 16 then
					a0 = 16
				end

				addr_stack @a3, frame.ks
				a1 = 0
				while a1 <u a0 do
					t0 = mem8[src_s + a1]
					t1 = mem8[a3 + a1]
					t0 ~= t1
					mem8[dst_s + a1] = t0
					a1 += 1
				end

				src_s += a0
				dst_s += a0
				rem_s -= a0
			end

			// Scrub cb and ks
			t0 = 0
			mem64[cb_p + 0] = t0
			mem64[cb_p + 8] = t0
			addr_stack @a3, frame.ks
			mem64[a3 + 0] = t0
			mem64[a3 + 8] = t0
		end
		ret
	end

// ---- Internal: gcm_ghash_update(x16, h16, data, len) ----
// Feeds data || 0-pad to 16-byte boundary into GHASH state x16.
align 4
gcm_ghash_update:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let x_s @ abi.s0, h_s @ abi.s1, cur_s @ abi.s2, rem_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			x_s = a0
			h_s = a1
			cur_s = a2
			rem_s = a3

			while rem_s >=u 16 do
				t0 = mem64[x_s + 0]
				t1 = mem64[cur_s + 0]
				t0 ~= t1
				mem64[x_s + 0] = t0

				t0 = mem64[x_s + 8]
				t1 = mem64[cur_s + 8]
				t0 ~= t1
				mem64[x_s + 8] = t0

				a0 = x_s
				a1 = h_s
				invoke ghash_mul

				cur_s += 16
				rem_s -= 16
			end

			if rem_s ~= 0 then
				a2 = 0
				while a2 <u rem_s do
					t0 = mem8[x_s + a2]
					t1 = mem8[cur_s + a2]
					t0 ~= t1
					mem8[x_s + a2] = t0
					a2 += 1
				end
				a0 = x_s
				a1 = h_s
				invoke ghash_mul
			end
		end
		ret
	end

// ---- Internal: gcm_compute_tag(ctx, params, ct_ptr, tag_out16) ----
align 4
gcm_compute_tag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx_s @ abi.s0, p_s @ abi.s1, ct_s @ abi.s2, tag_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(h: u8[16], j0: u8[16], gh: u8[16], s: u8[16]), align 16
			ctx_s = a0
			p_s = a1
			ct_s = a2
			tag_s = a3

			// Zero gh[0..15] and s[0..15] (s used as 0^128 input for H = AES_K(0^128))
			t0 = 0
			mem64[stack + frame.gh] = t0
			mem64[stack + frame.gh + 8] = t0
			mem64[stack + frame.s] = t0
			mem64[stack + frame.s + 8] = t0

			// H = AES_K(0^128)
			a0 = ctx_s
			addr_stack @a1, frame.s
			addr_stack @a2, frame.h
			invoke encrypt_block

			// GHASH over AAD
			addr_stack @a0, frame.gh
			addr_stack @a1, frame.h
			a2 = mem64[p_s + AesGcmParams.aad]
			a3 = mem64[p_s + AesGcmParams.aad_len]
			invoke gcm_ghash_update

			// GHASH over ciphertext
			addr_stack @a0, frame.gh
			addr_stack @a1, frame.h
			a2 = ct_s
			a3 = mem64[p_s + AesGcmParams.len]
			invoke gcm_ghash_update

			// Build lens = be64(aad_len * 8) || be64(len * 8) in j0 (disjoint lifetime from J0)
			addr_stack @a2, frame.j0
			t0 = mem64[p_s + AesGcmParams.aad_len]
			t0 <<= 3
			a3 = 8
			while a3 ~= 0 do
				a3 -= 1
				mem8[a2 + a3] = t0
				t0 >>= 8
			end
			t0 = mem64[p_s + AesGcmParams.len]
			t0 <<= 3
			a3 = 16
			while a3 >u 8 do
				a3 -= 1
				mem8[a2 + a3] = t0
				t0 >>= 8
			end

			// GHASH over lens (16 bytes)
			addr_stack @a0, frame.gh
			addr_stack @a1, frame.h
			addr_stack @a2, frame.j0
			a3 = 16
			invoke gcm_ghash_update

			// Build J0 = nonce[0..11] || 0x00, 0x00, 0x00, 0x01
			a1 = mem64[p_s + AesGcmParams.nonce]
			addr_stack @a2, frame.j0
			t0 = mem64[a1 + 0]
			mem64[a2 + 0] = t0
			t0 = mem32[a1 + 8]
			mem32[a2 + 8] = t0:32
			t0 = 0
			mem8[a2 + 12] = t0
			mem8[a2 + 13] = t0
			mem8[a2 + 14] = t0
			t0 = 1
			mem8[a2 + 15] = t0

			// S = AES_K(J0)
			a0 = ctx_s
			addr_stack @a1, frame.j0
			addr_stack @a2, frame.s
			invoke encrypt_block

			// tag_out = gh XOR S
			t0 = mem64[stack + frame.gh]
			t1 = mem64[stack + frame.s]
			t0 ~= t1
			mem64[tag_s + 0] = t0

			t0 = mem64[stack + frame.gh + 8]
			t1 = mem64[stack + frame.s + 8]
			t0 ~= t1
			mem64[tag_s + 8] = t0

			// Scrub h, j0, gh, s
			t0 = 0
			mem64[stack + frame.h] = t0
			mem64[stack + frame.h + 8] = t0
			mem64[stack + frame.j0] = t0
			mem64[stack + frame.j0 + 8] = t0
			mem64[stack + frame.gh] = t0
			mem64[stack + frame.gh + 8] = t0
			mem64[stack + frame.s] = t0
			mem64[stack + frame.s + 8] = t0
		end
		ret
	end

// ---- Internal: gcm_seal_ctx(ctx, params) -> bool ----
align 4
gcm_seal_ctx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let ctx_s @ abi.s0, p_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(icb: u8[16]), align 16
			ctx_s = a0
			p_s = a1

			// icb = inc32(J0) = nonce[0..11] || 0x00, 0x00, 0x00, 0x02
			a1 = mem64[p_s + AesGcmParams.nonce]
			addr_stack @a2, frame.icb
			t0 = mem64[a1 + 0]
			mem64[a2 + 0] = t0
			t0 = mem32[a1 + 8]
			mem32[a2 + 8] = t0:32
			t0 = 0
			mem8[a2 + 12] = t0
			mem8[a2 + 13] = t0
			mem8[a2 + 14] = t0
			t0 = 2
			mem8[a2 + 15] = t0

			// 1. Encrypt src -> dst via GCTR (in-place safe)
			a0 = ctx_s
			addr_stack @a1, frame.icb
			a2 = p_s
			invoke gcm_gctr

			// 2. Compute tag over AAD + ciphertext (dst)
			a0 = ctx_s
			a1 = p_s
			a2 = mem64[p_s + AesGcmParams.dst]
			a3 = mem64[p_s + AesGcmParams.tag]
			invoke gcm_compute_tag

			// Scrub icb
			t0 = 0
			mem64[stack + frame.icb] = t0
			mem64[stack + frame.icb + 8] = t0

			rv = 1
		end
		ret
	end

// ---- Internal: gcm_open_ctx(ctx, params) -> bool ----
align 4
gcm_open_ctx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx_s @ abi.s0, p_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(icb: u8[16], calc_tag: u8[16]), align 16
			ctx_s = a0
			p_s = a1

			// 1. Compute expected tag over AAD + ciphertext (src) BEFORE decrypting (in-place safe!)
			a0 = ctx_s
			a1 = p_s
			a2 = mem64[p_s + AesGcmParams.src]
			addr_stack @a3, frame.calc_tag
			invoke gcm_compute_tag

			// 2. Constant-time tag comparison (OR-accumulator over all 16 bytes, no early exit)
			a1 = mem64[p_s + AesGcmParams.tag]
			addr_stack @a2, frame.calc_tag
			a3 = 0
			a0 = 0
			while a0 <u 16 do
				t0 = mem8[a1 + a0]
				t1 = mem8[a2 + a0]
				t0 ~= t1
				a3 |= t0
				a0 += 1
			end

			// Scrub calc_tag
			t0 = 0
			mem64[stack + frame.calc_tag] = t0
			mem64[stack + frame.calc_tag + 8] = t0

			// 3. On mismatch, zero dst[0..len) and return 0; on match, decrypt src -> dst and return 1
			if a3 ~= 0 then
				a1 = mem64[p_s + AesGcmParams.dst]
				a2 = mem64[p_s + AesGcmParams.len]
				t0 = 0
				while a2 ~= 0 do
					mem8[a1] = t0
					a1 += 1
					a2 -= 1
				end
				rv = 0
			else
				a1 = mem64[p_s + AesGcmParams.nonce]
				addr_stack @a2, frame.icb
				t0 = mem64[a1 + 0]
				mem64[a2 + 0] = t0
				t0 = mem32[a1 + 8]
				mem32[a2 + 8] = t0:32
				t0 = 0
				mem8[a2 + 12] = t0
				mem8[a2 + 13] = t0
				mem8[a2 + 14] = t0
				t0 = 2
				mem8[a2 + 15] = t0

				a0 = ctx_s
				addr_stack @a1, frame.icb
				a2 = p_s
				invoke gcm_gctr

				t0 = 0
				mem64[stack + frame.icb] = t0
				mem64[stack + frame.icb + 8] = t0

				rv = 1
			end
		end
		ret
	end

// ---- NIST SP 800-38D: seal_128(params: *const AesGcmParams): bool ----
align 4
seal_128:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let p_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
			p_s = a0

			addr_stack @a0, frame.ctx
			a1 = mem64[p_s + AesGcmParams.key]
			invoke init_128

			addr_stack @a0, frame.ctx
			a1 = p_s
			invoke gcm_seal_ctx
			ok_s = rv

			// Scrub expanded key schedule on stack
			addr_stack @a1, frame.ctx
			a2 = 0
			t0 = 0
			while a2 <u AesCtx.SIZE do
				mem64[a1 + a2] = t0
				a2 += 8
			end

			rv = ok_s
		end
		ret
	end

// ---- NIST SP 800-38D: open_128(params: *const AesGcmParams): bool ----
align 4
open_128:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let p_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
			p_s = a0

			addr_stack @a0, frame.ctx
			a1 = mem64[p_s + AesGcmParams.key]
			invoke init_128

			addr_stack @a0, frame.ctx
			a1 = p_s
			invoke gcm_open_ctx
			ok_s = rv

			// Scrub expanded key schedule on stack
			addr_stack @a1, frame.ctx
			a2 = 0
			t0 = 0
			while a2 <u AesCtx.SIZE do
				mem64[a1 + a2] = t0
				a2 += 8
			end

			rv = ok_s
		end
		ret
	end

// ---- NIST SP 800-38D: seal_256(params: *const AesGcmParams): bool ----
align 4
seal_256:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let p_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
			p_s = a0

			addr_stack @a0, frame.ctx
			a1 = mem64[p_s + AesGcmParams.key]
			invoke init_256

			addr_stack @a0, frame.ctx
			a1 = p_s
			invoke gcm_seal_ctx
			ok_s = rv

			// Scrub expanded key schedule on stack
			addr_stack @a1, frame.ctx
			a2 = 0
			t0 = 0
			while a2 <u AesCtx.SIZE do
				mem64[a1 + a2] = t0
				a2 += 8
			end

			rv = ok_s
		end
		ret
	end

// ---- NIST SP 800-38D: open_256(params: *const AesGcmParams): bool ----
align 4
open_256:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let p_s @ abi.s0, ok_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ctx: AesCtx), align 16
			p_s = a0

			addr_stack @a0, frame.ctx
			a1 = mem64[p_s + AesGcmParams.key]
			invoke init_256

			addr_stack @a0, frame.ctx
			a1 = p_s
			invoke gcm_open_ctx
			ok_s = rv

			// Scrub expanded key schedule on stack
			addr_stack @a1, frame.ctx
			a2 = 0
			t0 = 0
			while a2 <u AesCtx.SIZE do
				mem64[a1 + a2] = t0
				a2 += 8
			end

			rv = ok_s
		end
		ret
	end

end
