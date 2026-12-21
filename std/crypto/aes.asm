// std/crypto/aes.asm — Layer 1: Freestanding 6-ABI Portable FIPS 197 AES-128/192/256 + Modes & AEAD Suite
// Dependencies: std/crypto/ct.asm (constant-time tag verification & key/state zeroing)
// Zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe (never touches abi.s5/r15/x28/x18).
// Regions: rodata, text
//
// Modes & AEADs:
//   - Raw block:   init_128, init_192, init_256, encrypt_block, decrypt_block (FIPS 197)
//   - Block modes: ecb_encrypt/decrypt, cbc_encrypt/decrypt, ctr_xor, cfb128_encrypt/decrypt, ofb_xor (NIST SP 800-38A)
//                  (IV modes update the caller's 16-byte IV buffer in-place to the final chaining/counter block.)
//   - Disk / MAC:  xts_encrypt/decrypt (IEEE P1619 + ciphertext stealing), cmac (RFC 4493)
//   - Key Wrap:    kw_wrap, kw_unwrap (RFC 3394, constant-time AIV check)
//   - AEADs:       ccm_seal/open (RFC 3610), gcm_siv_seal/open (RFC 8452), ocb3_seal/open (RFC 7253)

module_version 1, 0, 0

import "std/crypto/ct.asm" as ct

// ============================================================================
// Constants & Structs (C layout)
// ============================================================================

BLOCK_SIZE = 16
KEY128_SIZE = 16
KEY192_SIZE = 24
KEY256_SIZE = 32

struct AesKey, layout=c
	enc_rk: u32[60]
	dec_rk: u32[60]
	rounds: u32
	_pad: u32
end
assert AesKey.SIZE == 488
assert AesKey.enc_rk == 0
assert AesKey.dec_rk == 240
assert AesKey.rounds == 480
assert AesKey._pad == 484

struct AesModeParams, layout=c
	key: u64
	iv: u64
	src: u64
	dst: u64
	len: u64
end
assert AesModeParams.SIZE == 40
assert AesModeParams.key == 0
assert AesModeParams.iv == 8
assert AesModeParams.src == 16
assert AesModeParams.dst == 24
assert AesModeParams.len == 32

struct AesXtsParams, layout=c
	key1: u64
	key2: u64
	tweak16: u64
	src: u64
	dst: u64
	len: u64
end
assert AesXtsParams.SIZE == 48
assert AesXtsParams.key1 == 0
assert AesXtsParams.key2 == 8
assert AesXtsParams.tweak16 == 16
assert AesXtsParams.src == 24
assert AesXtsParams.dst == 32
assert AesXtsParams.len == 40

struct AesAeadParams, layout=c
	key: u64
	nonce: u64
	nonce_len: u64
	aad: u64
	aad_len: u64
	src: u64
	dst: u64
	len: u64
	tag: u64
	tag_len: u64
end
assert AesAeadParams.SIZE == 80
assert AesAeadParams.key == 0
assert AesAeadParams.nonce == 8
assert AesAeadParams.nonce_len == 16
assert AesAeadParams.aad == 24
assert AesAeadParams.aad_len == 32
assert AesAeadParams.src == 40
assert AesAeadParams.dst == 48
assert AesAeadParams.len == 56
assert AesAeadParams.tag == 64
assert AesAeadParams.tag_len == 72

// ============================================================================
// Internal Contracts
// ============================================================================

// prove: secret_mem abi.arg0, abi.arg1
contract _bp_gf256_inv
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// prove: secret_mem abi.arg0
contract _aes_sub_bytes
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

// prove: secret_mem abi.arg0
contract _aes_inv_sub_bytes
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

// prove: secret abi.arg0
contract _aes_sub_word
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end

// prove: secret abi.arg0
contract _aes_inv_mix_col
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract _aes_init_common
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

contract _aes_valid_key
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg1, abi.arg2
contract _aes_xor16
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg1
contract _aes_copy
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret_mem abi.arg0
contract _aes_dbl_be128
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret_mem abi.arg0
contract _aes_xts_mul_alpha
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret_mem abi.arg0, abi.arg1
contract _aes_polyval_mul
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _aes_polyval_update
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 176
	stack_net 0
end

contract _aes_gcm_siv_derive
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 624
	stack_net 0
end

contract _aes_gcm_siv_polyval_msg
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end

contract _aes_gcm_siv_ctr
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

contract _aes_ccm_validate
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _aes_ccm_cbc_mac
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 496
	stack_net 0
end

contract _aes_ccm_ctr
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

contract _aes_ocb3_l_ntz
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _aes_ocb3_init_offset
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

contract _aes_ocb3_hash
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// ============================================================================
// Public Contracts & Hydro FFI Signatures
// ============================================================================

// hydro: function init_128(k: *AesKey, key16: *const u8)
contract init_128
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function init_192(k: *AesKey, key24: *const u8)
contract init_192
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function init_256(k: *AesKey, key32: *const u8)
contract init_256
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function encrypt_block(k: *const AesKey, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function decrypt_block(k: *const AesKey, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function ecb_encrypt(p: *const AesModeParams): bool
contract ecb_encrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 432
	stack_net 0
end

// hydro: function ecb_decrypt(p: *const AesModeParams): bool
contract ecb_decrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 400
	stack_net 0
end

// hydro: function cbc_encrypt(p: *const AesModeParams): bool
contract cbc_encrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function cbc_decrypt(p: *const AesModeParams): bool
contract cbc_decrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function ctr_xor(p: *const AesModeParams): bool
contract ctr_xor
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function cfb128_encrypt(p: *const AesModeParams): bool
contract cfb128_encrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function cfb128_decrypt(p: *const AesModeParams): bool
contract cfb128_decrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 464
	stack_net 0
end

// hydro: function ofb_xor(p: *const AesModeParams): bool
contract ofb_xor
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function xts_encrypt(p: *const AesXtsParams): bool
contract xts_encrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function xts_decrypt(p: *const AesXtsParams): bool
contract xts_decrypt
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 528
	stack_net 0
end

// hydro: function cmac(k: *const AesKey, msg: *const u8, len: usize, tag16: *u8)
contract cmac
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 496
	stack_net 0
end

// hydro: function kw_wrap(k: *const AesKey, src: *const u8, len: usize, dst: *u8): (usize, bool)
contract kw_wrap
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

// hydro: function kw_unwrap(k: *const AesKey, src: *const u8, len: usize, dst: *u8): (usize, bool)
contract kw_unwrap
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function ccm_seal(p: *const AesAeadParams): bool
contract ccm_seal
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 592
	stack_net 0
end

// hydro: function ccm_open(p: *const AesAeadParams): bool
contract ccm_open
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 592
	stack_net 0
end

// hydro: function gcm_siv_seal(p: *const AesAeadParams): bool
contract gcm_siv_seal
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 1232
	stack_net 0
end

// hydro: function gcm_siv_open(p: *const AesAeadParams): bool
contract gcm_siv_open
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 1232
	stack_net 0
end

// hydro: function ocb3_seal(p: *const AesAeadParams): bool
contract ocb3_seal
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 720
	stack_net 0
end

// hydro: function ocb3_open(p: *const AesAeadParams): bool
contract ocb3_open
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 720
	stack_net 0
end

// ============================================================================
// Read-Only Constants (FIPS 197 Rcon, KW AIV — zero S-box tables!)
// ============================================================================

region rodata, align=16

_aes_rcon:
	byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36
	assert $ - _aes_rcon == 10

_aes_kw_aiv:
	byte 0xa6, 0xa6, 0xa6, 0xa6, 0xa6, 0xa6, 0xa6, 0xa6
	assert $ - _aes_kw_aiv == 8

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- Internal: _bp_gf256_inv(dst: *u16, src: *const u16) ----
// Constant-time leaf bitsliced Boyar-Peralta / Canright GF(((2^2)^2)^2) normal-basis inverter.
// Computes dst[0..7] = inv(src[0..7]) on 16 parallel lanes; zeros all stack locals before return.
align 4
_bp_gf256_inv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let p_ptr @ abi.s0, q_ptr @ abi.s1, prod_p @ abi.s2, d_p @ abi.s3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(prod: u16[4], d: u16[4], tw: u16[2]), align 16
			p_ptr := a0
			q_ptr := a1
			addr_stack @prod_p, frame.prod
			addr_stack @d_p, frame.d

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

			// Zero all stack locals (prod, d, tw)
			t0 = 0
			mem64[prod_p + 0] = t0
			mem64[d_p + 0] = t0
			mem32[stack + frame.tw] = t0:32
		end
		ret
	end

// ---- Internal: _aes_sub_bytes(st_p: *u8) ----
// 100% constant-time bitsliced 16-byte AES forward SubBytes (Boyar-Peralta GF(2^8), zero tables).
align 4
_aes_sub_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let st_s @ abi.s0, p_ptr @ abi.s1, q_ptr @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(p: u16[8], q: u16[8]), align 16
			st_s := a0
			addr_stack @p_ptr, frame.p
			addr_stack @q_ptr, frame.q

			// Zero bit-planes p[0..7]
			t0 = 0
			mem64[p_ptr + 0] = t0
			mem64[p_ptr + 8] = t0

			// Bitslice st[15..0] -> p[0..7]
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

			// Shared Boyar-Peralta GF(2^8) normal-basis inverter: p = inv(q)
			a0 := p_ptr
			a1 := q_ptr
			invoke _bp_gf256_inv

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

			// Zero all stack locals (p, q)
			t0 = 0
			mem64[p_ptr + 0] = t0
			mem64[p_ptr + 8] = t0
			mem64[q_ptr + 0] = t0
			mem64[q_ptr + 8] = t0
		end
		ret
	end

// ---- Internal: _aes_inv_sub_bytes(st_p: *u8) ----
// 100% constant-time bitsliced 16-byte AES inverse InvSubBytes (shared _bp_gf256_inv, zero tables).
align 4
_aes_inv_sub_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let st_s @ abi.s0, p_ptr @ abi.s1, q_ptr @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(p: u16[8], q: u16[8]), align 16
			st_s := a0
			addr_stack @p_ptr, frame.p
			addr_stack @q_ptr, frame.q

			// Zero bit-planes p[0..7]
			t0 = 0
			mem64[p_ptr + 0] = t0
			mem64[p_ptr + 8] = t0

			// Bitslice st[15..0] -> p[0..7]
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

			// AES Inverse Top Linear Transform U_inv ^ 0xe7: p[0..7] -> q[0..7]
			a3 = 0xffff
			// q[0] = p[0] ^ p[1] ^ p[3] ^ p[6] ^ 0xffff
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 0] = t0

			// q[1] = p[4] ^ p[6] ^ 0xffff
			t0 = mem16[p_ptr + 8]
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 2] = t0

			// q[2] = p[0] ^ p[1] ^ p[4] ^ p[6] ^ 0xffff
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 4] = t0

			// q[3] = p[4] ^ p[7]
			t0 = mem16[p_ptr + 8]
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 6] = t0

			// q[4] = p[0] ^ p[1] ^ p[4] ^ p[5] ^ p[6]
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			mem16[q_ptr + 8] = t0

			// q[5] = p[0] ^ p[3] ^ p[4] ^ 0xffff
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 10] = t0

			// q[6] = p[2] ^ p[5] ^ p[7] ^ 0xffff
			t0 = mem16[p_ptr + 4]
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 12] = t0

			// q[7] = p[4] ^ p[6] ^ p[7] ^ 0xffff
			t0 = mem16[p_ptr + 8]
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			t0 ^= a3
			mem16[q_ptr + 14] = t0

			// Shared Boyar-Peralta GF(2^8) normal-basis inverter: p = inv(q)
			a0 := p_ptr
			a1 := q_ptr
			invoke _bp_gf256_inv

			// AES Inverse Bottom Linear Transform Uinv: p[0..7] -> q[0..7]
			// q[0] = p[6]
			t0 = mem16[p_ptr + 12]
			mem16[q_ptr + 0] = t0

			// q[1] = p[1] ^ p[5]
			t0 = mem16[p_ptr + 2]
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			mem16[q_ptr + 2] = t0

			// q[2] = p[0] ^ p[1] ^ p[3] ^ p[5]
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 2]
			t0 ^= t1
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			mem16[q_ptr + 4] = t0

			// q[3] = p[0] ^ p[1] ^ p[2] ^ p[5] ^ p[6] ^ p[7]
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

			// q[4] = p[2] ^ p[5]
			t0 = mem16[p_ptr + 4]
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			mem16[q_ptr + 8] = t0

			// q[5] = p[1] ^ p[2] ^ p[3] ^ p[4] ^ p[6] ^ p[7]
			t0 = mem16[p_ptr + 2]
			t1 = mem16[p_ptr + 4]
			t0 ^= t1
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t1 = mem16[p_ptr + 12]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 10] = t0

			// q[6] = p[1] ^ p[2] ^ p[3] ^ p[4] ^ p[5] ^ p[7]
			t0 = mem16[p_ptr + 2]
			t1 = mem16[p_ptr + 4]
			t0 ^= t1
			t1 = mem16[p_ptr + 6]
			t0 ^= t1
			t1 = mem16[p_ptr + 8]
			t0 ^= t1
			t1 = mem16[p_ptr + 10]
			t0 ^= t1
			t1 = mem16[p_ptr + 14]
			t0 ^= t1
			mem16[q_ptr + 12] = t0

			// q[7] = p[0] ^ p[5]
			t0 = mem16[p_ptr + 0]
			t1 = mem16[p_ptr + 10]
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

			// Zero all stack locals (p, q)
			t0 = 0
			mem64[p_ptr + 0] = t0
			mem64[p_ptr + 8] = t0
			mem64[q_ptr + 0] = t0
			mem64[q_ptr + 8] = t0
		end
		ret
	end

// ---- Internal: _aes_sub_word(w: u32) -> u32 ----
// Constant-time bitsliced SubWord via _aes_sub_bytes (zero tables, zeros stack buffer).
align 4
_aes_sub_word:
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

			a0 := buf_p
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

// ---- Internal: _aes_inv_mix_col(w: u32) -> u32 ----
// Applies FIPS 197 InvMixColumns to a single 32-bit column word (by0<<24 | by1<<16 | by2<<8 | by3).
align 4
_aes_inv_mix_col:
	do
		let wrd_in @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			// Unpack 4 bytes: sv0=by0, sv1=by1, sv2=by2, sv3=by3
			sv0:32 = wrd_in:32
			sv0:32 >>= 24
			sv1:32 = wrd_in:32
			sv1:32 >>= 16
			sv1:32 &= 0xff
			sv2:32 = wrd_in:32
			sv2:32 >>= 8
			sv2:32 &= 0xff
			sv3:32 = wrd_in:32
			sv3:32 &= 0xff

			// Precompute xtime^2 (u = xtime(xtime(by0^by2)), v = xtime(xtime(by1^by3)))
			// Fast FIPS 197 InvMixColumns equivalence:
			//   u = xtime(xtime(by0 ^ by2)), v = xtime(xtime(by1 ^ by3))
			//   by0 ^= u; by1 ^= v; by2 ^= u; by3 ^= v
			//   then apply forward MixColumns!
			a0 = sv0
			a0 ^= sv2
			// xtime(a0)
			t0 = a0
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a0 <<= 1
			a0 &= 0xff
			a0 ^= t1
			// xtime(a0)
			t0 = a0
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a0 <<= 1
			a0 &= 0xff
			a0 ^= t1

			a1 = sv1
			a1 ^= sv3
			// xtime(a1)
			t0 = a1
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a1 <<= 1
			a1 &= 0xff
			a1 ^= t1
			// xtime(a1)
			t0 = a1
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a1 <<= 1
			a1 &= 0xff
			a1 ^= t1

			sv0 ^= a0
			sv2 ^= a0
			sv1 ^= a1
			sv3 ^= a1

			// Forward MixColumns on (sv0, sv1, sv2, sv3)
			sv4 = sv0
			sv4 ^= sv1
			sv4 ^= sv2
			sv4 ^= sv3

			// o0 = sv0 ^ sv4 ^ xtime(sv0 ^ sv1)
			a0 = sv0
			a0 ^= sv1
			t0 = a0
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a0 <<= 1
			a0 &= 0xff
			a0 ^= t1
			a0 ^= sv0
			a0 ^= sv4

			// o1 = sv1 ^ sv4 ^ xtime(sv1 ^ sv2)
			a1 = sv1
			a1 ^= sv2
			t0 = a1
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a1 <<= 1
			a1 &= 0xff
			a1 ^= t1
			a1 ^= sv1
			a1 ^= sv4

			// o2 = sv2 ^ sv4 ^ xtime(sv2 ^ sv3)
			a2 = sv2
			a2 ^= sv3
			t0 = a2
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a2 <<= 1
			a2 &= 0xff
			a2 ^= t1
			a2 ^= sv2
			a2 ^= sv4

			// o3 = sv3 ^ sv4 ^ xtime(sv3 ^ sv0)
			a3 = sv3
			a3 ^= sv0
			t0 = a3
			t0 >>= 7
			t1 = 0
			t1 -= t0
			t0 = 0x1b
			t1 &= t0
			a3 <<= 1
			a3 &= 0xff
			a3 ^= t1
			a3 ^= sv3
			a3 ^= sv4

			a0:32 <<= 24
			a1:32 <<= 16
			a2:32 <<= 8
			a0:32 |= a1:32
			a0:32 |= a2:32
			a0:32 |= a3:32
			rv:32 = a0:32
		end
		ret
	end

// ---- Internal: _aes_init_common(k: *AesKey, key: *const u8, nk: u64, nr: u64) ----
align 4
_aes_init_common:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, sbox_p @ abi.s1, rcon_p @ abi.s2, idx @ abi.s3, nk_s @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nr_v: u64, total_v: u64, rem_v: u64, rc_v: u64), align 16
			key_p := a0
			nk_s := a2
			mem64[stack + frame.nr_v] = a3
			t0 = a3
			t0 += 1
			t0 <<= 2
			mem64[stack + frame.total_v] = t0

			addr @rcon_p, _aes_rcon

			mem32[key_p + AesKey.rounds] = a3:32
			t0 = 0
			mem32[key_p + AesKey._pad] = t0:32

			// Load initial nk big-endian u32 words
			idx = 0
			while idx <u nk_s do
				a2 = idx
				a2 <<= 2
				a3 = mem8[a1 + a2]
				a3:32 <<= 24
				t1 = a2
				t1 += 1
				t0 = mem8[a1 + t1]
				t0:32 <<= 16
				a3:32 |= t0:32
				t1 += 1
				t0 = mem8[a1 + t1]
				t0:32 <<= 8
				a3:32 |= t0:32
				t1 += 1
				t0 = mem8[a1 + t1]
				a3:32 |= t0:32
				mem32[key_p + idx * 4] = a3:32
				idx += 1
			end

			// Expand enc_rk[nk .. 4*(nr+1)-1]
			t0 = 0
			mem64[stack + frame.rem_v] = t0
			mem64[stack + frame.rc_v] = t0

			t1 = mem64[stack + frame.total_v]
			while idx <u t1 do
				a2 = idx
				a2 -= 1
				a3 = mem32[key_p + a2 * 4]

				t0 = mem64[stack + frame.rem_v]
				if t0 == 0 then
					// RotWord(a3)
					t1:32 = a3:32
					a3:32 <<= 8
					t1:32 >>= 24
					a3:32 |= t1:32

					// SubWord
					a0:32 = a3:32
					invoke _aes_sub_word
					a3:32 = rv:32

					// XOR Rcon[rc_v] << 24
					a0 = mem64[stack + frame.rc_v]
					t0 = mem8[rcon_p + a0]
					t0:32 <<= 24
					a3:32 ^= t0:32
					a0 += 1
					mem64[stack + frame.rc_v] = a0
				else
					if nk_s == 8 then
						if t0 == 4 then
							a0:32 = a3:32
							invoke _aes_sub_word
							a3:32 = rv:32
						end
					end
				end

				a2 = idx
				a2 -= nk_s
				t0 = mem32[key_p + a2 * 4]
				a3:32 ^= t0:32
				mem32[key_p + idx * 4] = a3:32

				t0 = mem64[stack + frame.rem_v]
				t0 += 1
				if t0 == nk_s then
					t0 = 0
				end
				mem64[stack + frame.rem_v] = t0

				idx += 1
				t1 = mem64[stack + frame.total_v]
			end

			// Build Equivalent Inverse Cipher round keys dec_rk[0..4*(nr+1)-1]
			// Round 0 of dec_rk = Round nr of enc_rk
			// Round nr of dec_rk = Round 0 of enc_rk
			t1 = mem64[stack + frame.nr_v]
			t1 <<= 2
			sbox_p = key_p
			sbox_p += AesKey.dec_rk
			idx = 0
			while idx <u 4 do
				a2 = t1
				a2 += idx
				t0 = mem32[key_p + a2 * 4]
				mem32[sbox_p + idx * 4] = t0:32

				t0 = mem32[key_p + idx * 4]
				mem32[sbox_p + a2 * 4] = t0:32
				idx += 1
			end

			// Middle rounds r = 1 .. nr - 1: dec_rk[4*r + c] = InvMixCol(enc_rk[4*(nr-r) + c])
			idx = 1
			nk_s = mem64[stack + frame.nr_v]
			while idx <u nk_s do
				sbox_p = nk_s
				sbox_p -= idx
				sbox_p <<= 2
				rcon_p = idx
				rcon_p <<= 2
				rcon_p += 60

				// 4 columns per round (dec_rk starts at word offset 60)
				t0 = mem32[key_p + sbox_p * 4]
				a0:32 = t0:32
				invoke _aes_inv_mix_col
				mem32[key_p + rcon_p * 4] = rv:32

				sbox_p += 1
				rcon_p += 1
				t0 = mem32[key_p + sbox_p * 4]
				a0:32 = t0:32
				invoke _aes_inv_mix_col
				mem32[key_p + rcon_p * 4] = rv:32

				sbox_p += 1
				rcon_p += 1
				t0 = mem32[key_p + sbox_p * 4]
				a0:32 = t0:32
				invoke _aes_inv_mix_col
				mem32[key_p + rcon_p * 4] = rv:32

				sbox_p += 1
				rcon_p += 1
				t0 = mem32[key_p + sbox_p * 4]
				a0:32 = t0:32
				invoke _aes_inv_mix_col
				mem32[key_p + rcon_p * 4] = rv:32

				idx += 1
			end

			// Zero all stack locals (nr_v, total_v, rem_v, rc_v)
			t0 = 0
			mem64[stack + frame.nr_v] = t0
			mem64[stack + frame.total_v] = t0
			mem64[stack + frame.rem_v] = t0
			mem64[stack + frame.rc_v] = t0
		end
		ret
	end

// ---- Public: init_128(k: *AesKey, key16: *const u8) ----
align 4
init_128:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a2 = 4
			a3 = 10
			invoke _aes_init_common
		end
		ret
	end

// ---- Public: init_192(k: *AesKey, key24: *const u8) ----
align 4
init_192:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a2 = 6
			a3 = 12
			invoke _aes_init_common
		end
		ret
	end

// ---- Public: init_256(k: *AesKey, key32: *const u8) ----
align 4
init_256:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a2 = 8
			a3 = 14
			invoke _aes_init_common
		end
		ret
	end

// ---- Internal: _aes_valid_key(k: *const AesKey) -> bool ----
align 4
_aes_valid_key:
	do
		let k_in @ abi.arg0, t0 @ abi.t0, rv @ abi.ret0
		if k_in == 0 then
			rv = 0
			ret
		end
		t0 = mem32[k_in + AesKey.rounds]
		if t0 == 10 then
			rv = 1
			ret
		end
		if t0 == 12 then
			rv = 1
			ret
		end
		if t0 == 14 then
			rv = 1
			ret
		end
		rv = 0
		ret
	end

// ---- Internal: _aes_xor16(dst: *u8, a: *const u8, b: *const u8) ----
align 4
_aes_xor16:
	do
		let dst_p @ abi.arg0, pa @ abi.arg1, pb @ abi.arg2
		let idx @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		idx = 0
		while idx <u 16 do
			t0 = mem8[pa + idx]
			t1 = mem8[pb + idx]
			t0 ^= t1
			mem8[dst_p + idx] = t0
			idx += 1
		end
		ret
	end

// ---- Internal: _aes_copy(dst: *u8, src: *const u8, n: usize) ----
align 4
_aes_copy:
	do
		let dst_p @ abi.arg0, src_p @ abi.arg1, n_in @ abi.arg2
		let idx @ abi.arg3, t0 @ abi.t0
		idx = 0
		while idx <u n_in do
			t0 = mem8[src_p + idx]
			mem8[dst_p + idx] = t0
			idx += 1
		end
		ret
	end

// ---- Public: encrypt_block(k: *const AesKey, in16: *const u8, out16: *u8) ----
align 4
encrypt_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, out_p @ abi.s1, st_p @ abi.s2, rnd @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u8[16], b0_v: u64, b1_v: u64, b2_v: u64, b3_v: u64, tt_v: u64), align 16
			key_p := a0
			out_p := a2
			addr_stack @st_p, frame.st

			// Copy input & initial AddRoundKey (round 0)
			rnd = 0
			while rnd <u 4 do
				a0 = mem32[key_p + rnd * 4]
				a2 = rnd
				a2 <<= 2
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1:32 >>= 24
				t0 ^= t1
				mem8[st_p + a2] = t0

				a2 += 1
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1:32 >>= 16
				t1 &= 0xff
				t0 ^= t1
				mem8[st_p + a2] = t0

				a2 += 1
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1:32 >>= 8
				t1 &= 0xff
				t0 ^= t1
				mem8[st_p + a2] = t0

				a2 += 1
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1 &= 0xff
				t0 ^= t1
				mem8[st_p + a2] = t0
				rnd += 1
			end

			// Main rounds 1 .. nr - 1
			rnd = 1
			a3 = mem32[key_p + AesKey.rounds]
			while rnd <u a3 do
				// SubBytes (constant-time bitsliced Boyar-Peralta)
				a0 := st_p
				invoke _aes_sub_bytes

				// ShiftRows
				// row 1: (1,5,9,13) <- (5,9,13,1)
				t0 = mem8[st_p + 1]
				t1 = mem8[st_p + 5]
				mem8[st_p + 1] = t1
				t1 = mem8[st_p + 9]
				mem8[st_p + 5] = t1
				t1 = mem8[st_p + 13]
				mem8[st_p + 9] = t1
				mem8[st_p + 13] = t0

				// row 2: (2,6,10,14) <- (10,14,2,6)
				t0 = mem8[st_p + 2]
				t1 = mem8[st_p + 10]
				mem8[st_p + 2] = t1
				mem8[st_p + 10] = t0
				t0 = mem8[st_p + 6]
				t1 = mem8[st_p + 14]
				mem8[st_p + 6] = t1
				mem8[st_p + 14] = t0

				// row 3: (3,7,11,15) <- (15,3,7,11)
				t0 = mem8[st_p + 15]
				t1 = mem8[st_p + 11]
				mem8[st_p + 15] = t1
				t1 = mem8[st_p + 7]
				mem8[st_p + 11] = t1
				t1 = mem8[st_p + 3]
				mem8[st_p + 7] = t1
				mem8[st_p + 3] = t0

				// MixColumns + AddRoundKey
				a2 = 0
				while a2 <u 4 do
					a0 = a2
					a0 <<= 2
					t0 = mem8[st_p + a0]
					mem64[stack + frame.b0_v] = t0
					a0 += 1
					t1 = mem8[st_p + a0]
					mem64[stack + frame.b1_v] = t1
					t0 ^= t1
					a0 += 1
					t1 = mem8[st_p + a0]
					mem64[stack + frame.b2_v] = t1
					t0 ^= t1
					a0 += 1
					t1 = mem8[st_p + a0]
					mem64[stack + frame.b3_v] = t1
					t0 ^= t1
					mem64[stack + frame.tt_v] = t0

					// Load round key word enc_rk[4*rnd + a2] into a3
					a3 = rnd
					a3 <<= 2
					a3 += a2
					a3 = mem32[key_p + a3 * 4]

					// col[0] = b0 ^ tt ^ xtime(b0 ^ b1) ^ rk_b0
					a1 = mem64[stack + frame.b0_v]
					t0 = mem64[stack + frame.b1_v]
					t0 ^= a1
					t1 = t0
					t1 >>= 7
					a0 = 0
					a0 -= t1
					t1 = 0x1b
					a0 &= t1
					t0 <<= 1
					t0 &= 0xff
					t0 ^= a0
					t0 ^= a1
					t1 = mem64[stack + frame.tt_v]
					t0 ^= t1
					a0:32 = a3:32
					a0:32 >>= 24
					t0 ^= a0
					a0 = a2
					a0 <<= 2
					mem8[st_p + a0] = t0

					// col[1] = b1 ^ tt ^ xtime(b1 ^ b2) ^ rk_b1
					a1 = mem64[stack + frame.b1_v]
					t0 = mem64[stack + frame.b2_v]
					t0 ^= a1
					t1 = t0
					t1 >>= 7
					a0 = 0
					a0 -= t1
					t1 = 0x1b
					a0 &= t1
					t0 <<= 1
					t0 &= 0xff
					t0 ^= a0
					t0 ^= a1
					t1 = mem64[stack + frame.tt_v]
					t0 ^= t1
					a0:32 = a3:32
					a0:32 >>= 16
					a0 &= 0xff
					t0 ^= a0
					a0 = a2
					a0 <<= 2
					a0 += 1
					mem8[st_p + a0] = t0

					// col[2] = b2 ^ tt ^ xtime(b2 ^ b3) ^ rk_b2
					a1 = mem64[stack + frame.b2_v]
					t0 = mem64[stack + frame.b3_v]
					t0 ^= a1
					t1 = t0
					t1 >>= 7
					a0 = 0
					a0 -= t1
					t1 = 0x1b
					a0 &= t1
					t0 <<= 1
					t0 &= 0xff
					t0 ^= a0
					t0 ^= a1
					t1 = mem64[stack + frame.tt_v]
					t0 ^= t1
					a0:32 = a3:32
					a0:32 >>= 8
					a0 &= 0xff
					t0 ^= a0
					a0 = a2
					a0 <<= 2
					a0 += 2
					mem8[st_p + a0] = t0

					// col[3] = b3 ^ tt ^ xtime(b3 ^ b0) ^ rk_b3
					a1 = mem64[stack + frame.b3_v]
					t0 = mem64[stack + frame.b0_v]
					t0 ^= a1
					t1 = t0
					t1 >>= 7
					a0 = 0
					a0 -= t1
					t1 = 0x1b
					a0 &= t1
					t0 <<= 1
					t0 &= 0xff
					t0 ^= a0
					t0 ^= a1
					t1 = mem64[stack + frame.tt_v]
					t0 ^= t1
					a0:32 = a3:32
					a0 &= 0xff
					t0 ^= a0
					a0 = a2
					a0 <<= 2
					a0 += 3
					mem8[st_p + a0] = t0

					a2 += 1
				end

				rnd += 1
				a3 = mem32[key_p + AesKey.rounds]
			end

			// Final round (nr): SubBytes, ShiftRows, AddRoundKey -> out_p
			a0 := st_p
			invoke _aes_sub_bytes

			// ShiftRows
			t0 = mem8[st_p + 1]
			t1 = mem8[st_p + 5]
			mem8[st_p + 1] = t1
			t1 = mem8[st_p + 9]
			mem8[st_p + 5] = t1
			t1 = mem8[st_p + 13]
			mem8[st_p + 9] = t1
			mem8[st_p + 13] = t0

			t0 = mem8[st_p + 2]
			t1 = mem8[st_p + 10]
			mem8[st_p + 2] = t1
			mem8[st_p + 10] = t0
			t0 = mem8[st_p + 6]
			t1 = mem8[st_p + 14]
			mem8[st_p + 6] = t1
			mem8[st_p + 14] = t0

			t0 = mem8[st_p + 15]
			t1 = mem8[st_p + 11]
			mem8[st_p + 15] = t1
			t1 = mem8[st_p + 7]
			mem8[st_p + 11] = t1
			t1 = mem8[st_p + 3]
			mem8[st_p + 7] = t1
			mem8[st_p + 3] = t0

			// Final AddRoundKey -> out_p
			a3 = rnd
			a3 <<= 2
			a2 = 0
			while a2 <u 4 do
				a1 = a3
				a1 += a2
				a0 = mem32[key_p + a1 * 4]
				a1 = a2
				a1 <<= 2

				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1:32 >>= 24
				t0 ^= t1
				mem8[out_p + a1] = t0

				a1 += 1
				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1:32 >>= 16
				t1 &= 0xff
				t0 ^= t1
				mem8[out_p + a1] = t0

				a1 += 1
				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1:32 >>= 8
				t1 &= 0xff
				t0 ^= t1
				mem8[out_p + a1] = t0

				a1 += 1
				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1 &= 0xff
				t0 ^= t1
				mem8[out_p + a1] = t0

				a2 += 1
			end

			// Zero all stack locals (st, b0_v..b3_v, tt_v)
			t0 = 0
			mem64[st_p + 0] = t0
			mem64[st_p + 8] = t0
			mem64[stack + frame.b0_v] = t0
			mem64[stack + frame.b1_v] = t0
			mem64[stack + frame.b2_v] = t0
			mem64[stack + frame.b3_v] = t0
			mem64[stack + frame.tt_v] = t0
		end
		ret
	end

// ---- Public: decrypt_block(k: *const AesKey, in16: *const u8, out16: *u8) ----
// FIPS 197 §5.3.5 Equivalent Inverse Cipher using precomputed dec_rk.
align 4
decrypt_block:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, out_p @ abi.s1, st_p @ abi.s2, rnd @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u8[16], col_v: u64), align 16
			key_p := a0
			out_p := a2
			addr_stack @st_p, frame.st

			// Copy input & initial AddRoundKey (dec_rk round 0; dec_rk starts at word 60)
			rnd = 0
			while rnd <u 4 do
				a2 = rnd
				a2 += 60
				a0 = mem32[key_p + a2 * 4]
				a2 = rnd
				a2 <<= 2
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1:32 >>= 24
				t0 ^= t1
				mem8[st_p + a2] = t0

				a2 += 1
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1:32 >>= 16
				t1 &= 0xff
				t0 ^= t1
				mem8[st_p + a2] = t0

				a2 += 1
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1:32 >>= 8
				t1 &= 0xff
				t0 ^= t1
				mem8[st_p + a2] = t0

				a2 += 1
				t0 = mem8[a1 + a2]
				t1:32 = a0:32
				t1 &= 0xff
				t0 ^= t1
				mem8[st_p + a2] = t0
				rnd += 1
			end

			// Main rounds 1 .. nr - 1
			rnd = 1
			a3 = mem32[key_p + AesKey.rounds]
			while rnd <u a3 do
				// InvSubBytes (constant-time bitsliced Boyar-Peralta)
				a0 := st_p
				invoke _aes_inv_sub_bytes

				// InvShiftRows
				// row 1: (1,5,9,13) <- (13,1,5,9)
				t0 = mem8[st_p + 13]
				t1 = mem8[st_p + 9]
				mem8[st_p + 13] = t1
				t1 = mem8[st_p + 5]
				mem8[st_p + 9] = t1
				t1 = mem8[st_p + 1]
				mem8[st_p + 5] = t1
				mem8[st_p + 1] = t0

				// row 2: (2,6,10,14) <- (10,14,2,6)
				t0 = mem8[st_p + 2]
				t1 = mem8[st_p + 10]
				mem8[st_p + 2] = t1
				mem8[st_p + 10] = t0
				t0 = mem8[st_p + 6]
				t1 = mem8[st_p + 14]
				mem8[st_p + 6] = t1
				mem8[st_p + 14] = t0

				// row 3: (3,7,11,15) <- (7,11,15,3)
				t0 = mem8[st_p + 3]
				t1 = mem8[st_p + 7]
				mem8[st_p + 3] = t1
				t1 = mem8[st_p + 11]
				mem8[st_p + 7] = t1
				t1 = mem8[st_p + 15]
				mem8[st_p + 11] = t1
				mem8[st_p + 15] = t0

				// InvMixColumns + AddRoundKey(dec_rk[4*rnd + col])
				t0 = 0
				mem64[stack + frame.col_v] = t0
				while t0 <u 4 do
					a1 = t0
					a1 <<= 2
					a0 = mem8[st_p + a1]
					a0:32 <<= 24
					a1 += 1
					t1 = mem8[st_p + a1]
					t1:32 <<= 16
					a0:32 |= t1:32
					a1 += 1
					t1 = mem8[st_p + a1]
					t1:32 <<= 8
					a0:32 |= t1:32
					a1 += 1
					t1 = mem8[st_p + a1]
					a0:32 |= t1:32

					invoke _aes_inv_mix_col

					t0 = mem64[stack + frame.col_v]
					a2 = rnd
					a2 <<= 2
					a2 += t0
					a2 += 60
					a3 = mem32[key_p + a2 * 4]
					rv:32 ^= a3:32

					a1 = t0
					a1 <<= 2
					t1:32 = rv:32
					t1:32 >>= 24
					mem8[st_p + a1] = t1
					a1 += 1
					t1:32 = rv:32
					t1:32 >>= 16
					t1 &= 0xff
					mem8[st_p + a1] = t1
					a1 += 1
					t1:32 = rv:32
					t1:32 >>= 8
					t1 &= 0xff
					mem8[st_p + a1] = t1
					a1 += 1
					t1:32 = rv:32
					t1 &= 0xff
					mem8[st_p + a1] = t1

					t0 += 1
					mem64[stack + frame.col_v] = t0
				end

				rnd += 1
				a3 = mem32[key_p + AesKey.rounds]
			end

			// Final round (nr): InvSubBytes, InvShiftRows, AddRoundKey(dec_rk) -> out_p
			a0 := st_p
			invoke _aes_inv_sub_bytes

			t0 = mem8[st_p + 13]
			t1 = mem8[st_p + 9]
			mem8[st_p + 13] = t1
			t1 = mem8[st_p + 5]
			mem8[st_p + 9] = t1
			t1 = mem8[st_p + 1]
			mem8[st_p + 5] = t1
			mem8[st_p + 1] = t0

			t0 = mem8[st_p + 2]
			t1 = mem8[st_p + 10]
			mem8[st_p + 2] = t1
			mem8[st_p + 10] = t0
			t0 = mem8[st_p + 6]
			t1 = mem8[st_p + 14]
			mem8[st_p + 6] = t1
			mem8[st_p + 14] = t0

			t0 = mem8[st_p + 3]
			t1 = mem8[st_p + 7]
			mem8[st_p + 3] = t1
			t1 = mem8[st_p + 11]
			mem8[st_p + 7] = t1
			t1 = mem8[st_p + 15]
			mem8[st_p + 11] = t1
			mem8[st_p + 15] = t0

			a3 = rnd
			a3 <<= 2
			a3 += 60
			a2 = 0
			while a2 <u 4 do
				a1 = a3
				a1 += a2
				a0 = mem32[key_p + a1 * 4]
				a1 = a2
				a1 <<= 2

				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1:32 >>= 24
				t0 ^= t1
				mem8[out_p + a1] = t0

				a1 += 1
				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1:32 >>= 16
				t1 &= 0xff
				t0 ^= t1
				mem8[out_p + a1] = t0

				a1 += 1
				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1:32 >>= 8
				t1 &= 0xff
				t0 ^= t1
				mem8[out_p + a1] = t0

				a1 += 1
				t0 = mem8[st_p + a1]
				t1:32 = a0:32
				t1 &= 0xff
				t0 ^= t1
				mem8[out_p + a1] = t0

				a2 += 1
			end

			// Zero all stack locals (st, col_v)
			t0 = 0
			mem64[st_p + 0] = t0
			mem64[st_p + 8] = t0
			mem64[stack + frame.col_v] = t0
		end
		ret
	end

// ============================================================================
// Classical Block Modes (NIST SP 800-38A)
// ============================================================================

// ---- Public: ecb_encrypt(p: *const AesModeParams): bool ----
align 4
ecb_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let key_p @ abi.s0, src_p @ abi.s1, dst_p @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			key_p = mem64[a0 + AesModeParams.key]
			src_p = mem64[a0 + AesModeParams.src]
			dst_p = mem64[a0 + AesModeParams.dst]
			len_s = mem64[a0 + AesModeParams.len]

			a0 := key_p
			invoke _aes_valid_key
			if rv == 0 then
				rv = 0
			else
				t0 = len_s
				t0 &= 15
				if t0 ~= 0 then
					rv = 0
				else
					if len_s == 0 then
						rv = 1
					else
						if src_p == 0 then
							rv = 0
						else
							if dst_p == 0 then
								rv = 0
							else
								off = 0
								while off <u len_s do
									a0 := key_p
									a1 = src_p
									a1 += off
									a2 = dst_p
									a2 += off
									invoke encrypt_block
									off += 16
								end
								rv = 1
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- Public: ecb_decrypt(p: *const AesModeParams): bool ----
align 4
ecb_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let key_p @ abi.s0, src_p @ abi.s1, dst_p @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			key_p = mem64[a0 + AesModeParams.key]
			src_p = mem64[a0 + AesModeParams.src]
			dst_p = mem64[a0 + AesModeParams.dst]
			len_s = mem64[a0 + AesModeParams.len]

			a0 := key_p
			invoke _aes_valid_key
			if rv == 0 then
				rv = 0
			else
				t0 = len_s
				t0 &= 15
				if t0 ~= 0 then
					rv = 0
				else
					if len_s == 0 then
						rv = 1
					else
						if src_p == 0 then
							rv = 0
						else
							if dst_p == 0 then
								rv = 0
							else
								off = 0
								while off <u len_s do
									a0 := key_p
									a1 = src_p
									a1 += off
									a2 = dst_p
									a2 += off
									invoke decrypt_block
									off += 16
								end
								rv = 1
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- Public: cbc_encrypt(p: *const AesModeParams): bool ----
// Updates p.iv[0..15] to the final ciphertext block for streaming calls.
align 4
cbc_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, chain_p @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chain: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesModeParams.key]
			len_s = mem64[prm + AesModeParams.len]
			addr_stack @chain_p, frame.chain

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[prm + AesModeParams.iv]
			if t0 == 0 then
				rv = 0
			end
			t0 = len_s
			t0 &= 15
			if t0 ~= 0 then
				rv = 0
			end
			if rv == 1 then
				if len_s >u 0 then
					t0 = mem64[prm + AesModeParams.src]
					a1 = mem64[prm + AesModeParams.dst]
					if t0 == 0 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if rv == 1 then
						a0 := chain_p
						a1 = mem64[prm + AesModeParams.iv]
						a2 = 16
						invoke _aes_copy

						off = 0
						while off <u len_s do
							a2 = mem64[prm + AesModeParams.src]
							a2 += off
							t0 = mem64[chain_p]
							t1 = mem64[a2]
							t0 ^= t1
							mem64[chain_p] = t0
							t0 = mem64[chain_p + 8]
							t1 = mem64[a2 + 8]
							t0 ^= t1
							mem64[chain_p + 8] = t0

							a0 := key_p
							a1 := chain_p
							a2 := chain_p
							invoke encrypt_block

							a0 = mem64[prm + AesModeParams.dst]
							a0 += off
							t0 = mem64[chain_p]
							t1 = mem64[chain_p + 8]
							mem64[a0] = t0
							mem64[a0 + 8] = t1

							off += 16
						end

						a0 = mem64[prm + AesModeParams.iv]
						a1 := chain_p
						a2 = 16
						invoke _aes_copy

						a0 := chain_p
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- Public: cbc_decrypt(p: *const AesModeParams): bool ----
// Updates p.iv[0..15] to the final ciphertext block for streaming calls. Safe for src == dst.
align 4
cbc_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, chain_p @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(chain: u8[16], ctblk: u8[16], ptblk: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesModeParams.key]
			len_s = mem64[prm + AesModeParams.len]
			addr_stack @chain_p, frame.chain

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[prm + AesModeParams.iv]
			if t0 == 0 then
				rv = 0
			end
			t0 = len_s
			t0 &= 15
			if t0 ~= 0 then
				rv = 0
			end
			if rv == 1 then
				if len_s >u 0 then
					t0 = mem64[prm + AesModeParams.src]
					a1 = mem64[prm + AesModeParams.dst]
					if t0 == 0 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if rv == 1 then
						a0 := chain_p
						a1 = mem64[prm + AesModeParams.iv]
						a2 = 16
						invoke _aes_copy

						off = 0
						while off <u len_s do
							addr_stack @a0, frame.ctblk
							a1 = mem64[prm + AesModeParams.src]
							a1 += off
							t0 = mem64[a1]
							t1 = mem64[a1 + 8]
							mem64[a0] = t0
							mem64[a0 + 8] = t1

							a0 := key_p
							addr_stack @a1, frame.ctblk
							addr_stack @a2, frame.ptblk
							invoke decrypt_block

							a0 = mem64[prm + AesModeParams.dst]
							a0 += off
							addr_stack @a1, frame.ptblk
							t0 = mem64[a1]
							t1 = mem64[chain_p]
							t0 ^= t1
							mem64[a0] = t0
							t0 = mem64[a1 + 8]
							t1 = mem64[chain_p + 8]
							t0 ^= t1
							mem64[a0 + 8] = t0

							addr_stack @a1, frame.ctblk
							t0 = mem64[a1]
							t1 = mem64[a1 + 8]
							mem64[chain_p] = t0
							mem64[chain_p + 8] = t1

							off += 16
						end

						a0 = mem64[prm + AesModeParams.iv]
						a1 := chain_p
						a2 = 16
						invoke _aes_copy

						a0 := chain_p
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.ctblk
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.ptblk
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- Public: ctr_xor(p: *const AesModeParams): bool ----
// 128-bit big-endian counter increment; arbitrary len; updates p.iv[0..15] to next counter.
align 4
ctr_xor:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, ctr_p @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctr: u8[16], ks: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesModeParams.key]
			len_s = mem64[prm + AesModeParams.len]
			addr_stack @ctr_p, frame.ctr

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[prm + AesModeParams.iv]
			if t0 == 0 then
				rv = 0
			end
			if rv == 1 then
				if len_s >u 0 then
					t0 = mem64[prm + AesModeParams.src]
					a1 = mem64[prm + AesModeParams.dst]
					if t0 == 0 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if rv == 1 then
						a0 := ctr_p
						a1 = mem64[prm + AesModeParams.iv]
						a2 = 16
						invoke _aes_copy

						off = 0
						while off <u len_s do
							a0 := key_p
							a1 := ctr_p
							addr_stack @a2, frame.ks
							invoke encrypt_block

							// Increment 128-bit big-endian counter ctr[15..0]
							a3 = 16
							t0 = 1
							while a3 >u 0 do
								a3 -= 1
								t1 = mem8[ctr_p + a3]
								t1 += t0
								t0 = t1
								t0 >>= 8
								t1 &= 0xff
								mem8[ctr_p + a3] = t1
							end

							a3 = len_s
							a3 -= off
							if a3 >u 16 then
								a3 = 16
							end
							a0 = mem64[prm + AesModeParams.src]
							a0 += off
							a1 = mem64[prm + AesModeParams.dst]
							a1 += off
							addr_stack @a2, frame.ks
							off += a3
							while a3 >u 0 do
								t0 = mem8[a0]
								t1 = mem8[a2]
								t0 ^= t1
								mem8[a1] = t0
								a0 += 1
								a1 += 1
								a2 += 1
								a3 -= 1
							end
						end

						a0 = mem64[prm + AesModeParams.iv]
						a1 := ctr_p
						a2 = 16
						invoke _aes_copy

						a0 := ctr_p
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.ks
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- Public: cfb128_encrypt(p: *const AesModeParams): bool ----
align 4
cfb128_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, iv_buf @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ivb: u8[16], ks: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesModeParams.key]
			len_s = mem64[prm + AesModeParams.len]
			addr_stack @iv_buf, frame.ivb

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[prm + AesModeParams.iv]
			if t0 == 0 then
				rv = 0
			end
			if rv == 1 then
				if len_s >u 0 then
					t0 = mem64[prm + AesModeParams.src]
					a1 = mem64[prm + AesModeParams.dst]
					if t0 == 0 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if rv == 1 then
						a0 := iv_buf
						a1 = mem64[prm + AesModeParams.iv]
						a2 = 16
						invoke _aes_copy

						off = 0
						while off <u len_s do
							a0 := key_p
							a1 := iv_buf
							addr_stack @a2, frame.ks
							invoke encrypt_block

							a3 = len_s
							a3 -= off
							if a3 >u 16 then
								a3 = 16
							end
							a0 = mem64[prm + AesModeParams.src]
							a0 += off
							a1 = mem64[prm + AesModeParams.dst]
							a1 += off
							addr_stack @a2, frame.ks
							while a3 >u 0 do
								t0 = mem8[a0]
								t1 = mem8[a2]
								t0 ^= t1
								mem8[a1] = t0
								a0 += 1
								a1 += 1
								a2 += 1
								a3 -= 1
							end

							a2 = len_s
							a2 -= off
							if a2 >u 16 then
								a2 = 16
							end
							a0 := iv_buf
							a1 = mem64[prm + AesModeParams.dst]
							a1 += off
							off += a2
							while a2 >u 0 do
								t0 = mem8[a1]
								mem8[a0] = t0
								a0 += 1
								a1 += 1
								a2 -= 1
							end
						end

						a0 = mem64[prm + AesModeParams.iv]
						a1 := iv_buf
						a2 = 16
						invoke _aes_copy

						a0 := iv_buf
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.ks
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- Public: cfb128_decrypt(p: *const AesModeParams): bool ----
align 4
cfb128_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, iv_buf @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ivb: u8[16], ks: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesModeParams.key]
			len_s = mem64[prm + AesModeParams.len]
			addr_stack @iv_buf, frame.ivb

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[prm + AesModeParams.iv]
			if t0 == 0 then
				rv = 0
			end
			if rv == 1 then
				if len_s >u 0 then
					t0 = mem64[prm + AesModeParams.src]
					a1 = mem64[prm + AesModeParams.dst]
					if t0 == 0 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if rv == 1 then
						a0 := iv_buf
						a1 = mem64[prm + AesModeParams.iv]
						a2 = 16
						invoke _aes_copy

						off = 0
						while off <u len_s do
							a0 := key_p
							a1 := iv_buf
							addr_stack @a2, frame.ks
							invoke encrypt_block

							a3 = len_s
							a3 -= off
							if a3 >u 16 then
								a3 = 16
							end
							a2 := a3
							a0 := iv_buf
							a1 = mem64[prm + AesModeParams.src]
							a1 += off
							while a2 >u 0 do
								t0 = mem8[a1]
								mem8[a0] = t0
								a0 += 1
								a1 += 1
								a2 -= 1
							end

							a3 = len_s
							a3 -= off
							if a3 >u 16 then
								a3 = 16
							end
							a0 = mem64[prm + AesModeParams.src]
							a0 += off
							a1 = mem64[prm + AesModeParams.dst]
							a1 += off
							addr_stack @a2, frame.ks
							off += a3
							while a3 >u 0 do
								t0 = mem8[a0]
								t1 = mem8[a2]
								t0 ^= t1
								mem8[a1] = t0
								a0 += 1
								a1 += 1
								a2 += 1
								a3 -= 1
							end
						end

						a0 = mem64[prm + AesModeParams.iv]
						a1 := iv_buf
						a2 = 16
						invoke _aes_copy

						a0 := iv_buf
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.ks
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- Public: ofb_xor(p: *const AesModeParams): bool ----
align 4
ofb_xor:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, iv_buf @ abi.s2, len_s @ abi.s3, off @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ivb: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesModeParams.key]
			len_s = mem64[prm + AesModeParams.len]
			addr_stack @iv_buf, frame.ivb

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[prm + AesModeParams.iv]
			if t0 == 0 then
				rv = 0
			end
			if rv == 1 then
				if len_s >u 0 then
					t0 = mem64[prm + AesModeParams.src]
					a1 = mem64[prm + AesModeParams.dst]
					if t0 == 0 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if rv == 1 then
						a0 := iv_buf
						a1 = mem64[prm + AesModeParams.iv]
						a2 = 16
						invoke _aes_copy

						off = 0
						while off <u len_s do
							a0 := key_p
							a1 := iv_buf
							a2 := iv_buf
							invoke encrypt_block

							a3 = len_s
							a3 -= off
							if a3 >u 16 then
								a3 = 16
							end
							a0 = mem64[prm + AesModeParams.src]
							a0 += off
							a1 = mem64[prm + AesModeParams.dst]
							a1 += off
							a2 := iv_buf
							off += a3
							while a3 >u 0 do
								t0 = mem8[a0]
								t1 = mem8[a2]
								t0 ^= t1
								mem8[a1] = t0
								a0 += 1
								a1 += 1
								a2 += 1
								a3 -= 1
							end
						end

						a0 = mem64[prm + AesModeParams.iv]
						a1 := iv_buf
						a2 = 16
						invoke _aes_copy

						a0 := iv_buf
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ============================================================================
// Disk Encryption (IEEE P1619 XTS), MAC (RFC 4493 CMAC), Key Wrap (RFC 3394)
// ============================================================================

// ---- Internal: _aes_dbl_be128(blk: *u8) ----
// Big-endian GF(2^128) doubling: blk = (blk << 1) ^ ((msb ? 0x87 : 0))
align 4
_aes_dbl_be128:
	do
		let blk @ abi.arg0, idx @ abi.arg1, carry @ abi.arg2, msb @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		msb = mem8[blk]
		msb >>= 7
		carry = 0
		idx = 16
		while idx >u 0 do
			idx -= 1
			t0 = mem8[blk + idx]
			t1 = t0
			t1 >>= 7
			t0 <<= 1
			t0 |= carry
			t0 &= 0xff
			mem8[blk + idx] = t0
			carry := t1
		end
		t0 = 0
		t0 -= msb
		t1 = 0x87
		t0 &= t1
		t1 = mem8[blk + 15]
		t1 ^= t0
		mem8[blk + 15] = t1
		ret
	end

// ---- Internal: _aes_xts_mul_alpha(tweak: *u8) ----
// IEEE P1619 little-endian GF(2^128) multiply by alpha (x^128 + x^7 + x^2 + x + 1).
align 4
_aes_xts_mul_alpha:
	do
		let twk @ abi.arg0, idx @ abi.arg1, carry @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		carry = 0
		idx = 0
		while idx <u 16 do
			t0 = mem8[twk + idx]
			t1 = t0
			t1 >>= 7
			t0 <<= 1
			t0 |= carry
			t0 &= 0xff
			mem8[twk + idx] = t0
			carry := t1
			idx += 1
		end
		t0 = 0
		t0 -= carry
		t1 = 0x87
		t0 &= t1
		t1 = mem8[twk]
		t1 ^= t0
		mem8[twk] = t1
		ret
	end

// ---- Public: xts_encrypt(p: *const AesXtsParams): bool ----
align 4
xts_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key1_p @ abi.s1, twk_p @ abi.s2, off @ abi.s3, full_end @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(twk: u8[16], tmp: u8[16], pp: u8[16], cc: u8[16], rem_v: u64), align 16
			prm := a0
			key1_p = mem64[prm + AesXtsParams.key1]
			addr_stack @twk_p, frame.twk

			a0 := key1_p
			invoke _aes_valid_key
			if rv == 0 then
				rv = 0
			else
				a0 = mem64[prm + AesXtsParams.key2]
				invoke _aes_valid_key
				if rv == 0 then
					rv = 0
				else
					t0 = mem64[prm + AesXtsParams.len]
					a1 = mem64[prm + AesXtsParams.tweak16]
					a2 = mem64[prm + AesXtsParams.src]
					a3 = mem64[prm + AesXtsParams.dst]
					if t0 <u 16 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if a2 == 0 then
						rv = 0
					end
					if a3 == 0 then
						rv = 0
					end
					if rv == 1 then
						// T = AES_Enc(key2, tweak16)
						a0 = mem64[prm + AesXtsParams.key2]
						a2 := twk_p
						invoke encrypt_block

						t0 = mem64[prm + AesXtsParams.len]
						t1 = t0
						t1 &= 15
						mem64[stack + frame.rem_v] = t1
						full_end = t0
						full_end -= t1
						if t1 ~= 0 then
							full_end -= 16
						end

						off = 0
						while off <u full_end do
							addr_stack @a0, frame.tmp
							a1 = mem64[prm + AesXtsParams.src]
							a1 += off
							t0 = mem64[a1]
							t1 = mem64[twk_p]
							t0 ^= t1
							mem64[a0] = t0
							t0 = mem64[a1 + 8]
							t1 = mem64[twk_p + 8]
							t0 ^= t1
							mem64[a0 + 8] = t0

							a0 := key1_p
							addr_stack @a1, frame.tmp
							addr_stack @a2, frame.tmp
							invoke encrypt_block

							a0 = mem64[prm + AesXtsParams.dst]
							a0 += off
							addr_stack @a1, frame.tmp
							t0 = mem64[a1]
							t1 = mem64[twk_p]
							t0 ^= t1
							mem64[a0] = t0
							t0 = mem64[a1 + 8]
							t1 = mem64[twk_p + 8]
							t0 ^= t1
							mem64[a0 + 8] = t0

							a0 := twk_p
							invoke _aes_xts_mul_alpha
							off += 16
						end

						t1 = mem64[stack + frame.rem_v]
						if t1 ~= 0 then
							// Ciphertext stealing for final (16 + rem) bytes at off
							// PP = Enc(k1, P_m ^ T_m) ^ T_m
							addr_stack @a0, frame.pp
							a1 = mem64[prm + AesXtsParams.src]
							a1 += off
							a2 := twk_p
							invoke _aes_xor16

							a0 := key1_p
							addr_stack @a1, frame.pp
							addr_stack @a2, frame.pp
							invoke encrypt_block

							addr_stack @a0, frame.pp
							addr_stack @a1, frame.pp
							a2 := twk_p
							invoke _aes_xor16

							// Form CC = P_{m+1}[0..rem-1] || PP[rem..15] BEFORE writing C_{m+1} (in-place safe)
							addr_stack @a0, frame.cc
							addr_stack @a1, frame.pp
							a2 = 16
							invoke _aes_copy

							addr_stack @a0, frame.cc
							a1 = mem64[prm + AesXtsParams.src]
							a1 += off
							a1 += 16
							a2 = mem64[stack + frame.rem_v]
							invoke _aes_copy

							// Write C_{m+1} = PP[0..rem-1]
							a0 = mem64[prm + AesXtsParams.dst]
							a0 += off
							a0 += 16
							addr_stack @a1, frame.pp
							a2 = mem64[stack + frame.rem_v]
							invoke _aes_copy

							// Advance tweak to T_{m+1}
							a0 := twk_p
							invoke _aes_xts_mul_alpha

							// C_m = Enc(k1, CC ^ T_{m+1}) ^ T_{m+1}
							addr_stack @a0, frame.cc
							addr_stack @a1, frame.cc
							a2 := twk_p
							invoke _aes_xor16

							a0 := key1_p
							addr_stack @a1, frame.cc
							addr_stack @a2, frame.cc
							invoke encrypt_block

							a0 = mem64[prm + AesXtsParams.dst]
							a0 += off
							addr_stack @a1, frame.cc
							a2 := twk_p
							invoke _aes_xor16
						end

						a0 := twk_p
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.tmp
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.pp
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.cc
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- Public: xts_decrypt(p: *const AesXtsParams): bool ----
align 4
xts_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key1_p @ abi.s1, twk_p @ abi.s2, off @ abi.s3, full_end @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(twk: u8[16], twk_next: u8[16], tmp: u8[16], pp: u8[16], cc: u8[16], rem_v: u64), align 16
			prm := a0
			key1_p = mem64[prm + AesXtsParams.key1]
			addr_stack @twk_p, frame.twk

			a0 := key1_p
			invoke _aes_valid_key
			if rv == 0 then
				rv = 0
			else
				a0 = mem64[prm + AesXtsParams.key2]
				invoke _aes_valid_key
				if rv == 0 then
					rv = 0
				else
					t0 = mem64[prm + AesXtsParams.len]
					a1 = mem64[prm + AesXtsParams.tweak16]
					a2 = mem64[prm + AesXtsParams.src]
					a3 = mem64[prm + AesXtsParams.dst]
					if t0 <u 16 then
						rv = 0
					end
					if a1 == 0 then
						rv = 0
					end
					if a2 == 0 then
						rv = 0
					end
					if a3 == 0 then
						rv = 0
					end
					if rv == 1 then
						a0 = mem64[prm + AesXtsParams.key2]
						a2 := twk_p
						invoke encrypt_block

						t0 = mem64[prm + AesXtsParams.len]
						t1 = t0
						t1 &= 15
						mem64[stack + frame.rem_v] = t1
						full_end = t0
						full_end -= t1
						if t1 ~= 0 then
							full_end -= 16
						end

						off = 0
						while off <u full_end do
							addr_stack @a0, frame.tmp
							a1 = mem64[prm + AesXtsParams.src]
							a1 += off
							t0 = mem64[a1]
							t1 = mem64[twk_p]
							t0 ^= t1
							mem64[a0] = t0
							t0 = mem64[a1 + 8]
							t1 = mem64[twk_p + 8]
							t0 ^= t1
							mem64[a0 + 8] = t0

							a0 := key1_p
							addr_stack @a1, frame.tmp
							addr_stack @a2, frame.tmp
							invoke decrypt_block

							a0 = mem64[prm + AesXtsParams.dst]
							a0 += off
							addr_stack @a1, frame.tmp
							t0 = mem64[a1]
							t1 = mem64[twk_p]
							t0 ^= t1
							mem64[a0] = t0
							t0 = mem64[a1 + 8]
							t1 = mem64[twk_p + 8]
							t0 ^= t1
							mem64[a0 + 8] = t0

							a0 := twk_p
							invoke _aes_xts_mul_alpha
							off += 16
						end

						t1 = mem64[stack + frame.rem_v]
						if t1 ~= 0 then
							// Save T_{m+1} = mul_alpha(T_m) while keeping T_m in twk_p
							addr_stack @a0, frame.twk_next
							a1 := twk_p
							a2 = 16
							invoke _aes_copy

							addr_stack @a0, frame.twk_next
							invoke _aes_xts_mul_alpha

							// Save C_{m+1} into tmp[0..rem-1] for in-place safety
							addr_stack @a0, frame.tmp
							a1 = mem64[prm + AesXtsParams.src]
							a1 += off
							a1 += 16
							a2 = mem64[stack + frame.rem_v]
							invoke _aes_copy

							// PP = Dec(k1, C_m ^ T_{m+1}) ^ T_{m+1}
							addr_stack @a0, frame.pp
							a1 = mem64[prm + AesXtsParams.src]
							a1 += off
							addr_stack @a2, frame.twk_next
							invoke _aes_xor16

							a0 := key1_p
							addr_stack @a1, frame.pp
							addr_stack @a2, frame.pp
							invoke decrypt_block

							addr_stack @a0, frame.pp
							addr_stack @a1, frame.pp
							addr_stack @a2, frame.twk_next
							invoke _aes_xor16

							// Write P_{m+1} = PP[0..rem-1]
							a0 = mem64[prm + AesXtsParams.dst]
							a0 += off
							a0 += 16
							addr_stack @a1, frame.pp
							a2 = mem64[stack + frame.rem_v]
							invoke _aes_copy

							// CC = C_{m+1}[0..rem-1] || PP[rem..15]
							addr_stack @a0, frame.cc
							addr_stack @a1, frame.pp
							a2 = 16
							invoke _aes_copy

							addr_stack @a0, frame.cc
							addr_stack @a1, frame.tmp
							a2 = mem64[stack + frame.rem_v]
							invoke _aes_copy

							// P_m = Dec(k1, CC ^ T_m) ^ T_m
							addr_stack @a0, frame.cc
							addr_stack @a1, frame.cc
							a2 := twk_p
							invoke _aes_xor16

							a0 := key1_p
							addr_stack @a1, frame.cc
							addr_stack @a2, frame.cc
							invoke decrypt_block

							a0 = mem64[prm + AesXtsParams.dst]
							a0 += off
							addr_stack @a1, frame.cc
							a2 := twk_p
							invoke _aes_xor16
						end

						a0 := twk_p
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.twk_next
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.tmp
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.pp
						a1 = 16
						invoke ct.memzero
						addr_stack @a0, frame.cc
						a1 = 16
						invoke ct.memzero
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- Public: cmac(k: *const AesKey, msg: *const u8, len: usize, tag16: *u8) ----
// RFC 4493 AES-CMAC (works with AES-128, AES-192, AES-256).
align 4
cmac:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, msg_p @ abi.s1, len_s @ abi.s2, tag_p @ abi.s3, off @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(subk: u8[16], acc: u8[16], last: u8[16], n_blk: u64), align 16
			key_p := a0
			msg_p := a1
			len_s := a2
			tag_p := a3

			// L = AES_Enc(k, 0^128), then K1 = dbl(L)
			addr_stack @a0, frame.acc
			a1 = 16
			invoke ct.memzero

			a0 := key_p
			addr_stack @a1, frame.acc
			addr_stack @a2, frame.subk
			invoke encrypt_block

			addr_stack @a0, frame.subk
			invoke _aes_dbl_be128

			// Determine number of blocks n_blk and whether final block is complete
			if len_s == 0 then
				// K2 = dbl(K1)
				addr_stack @a0, frame.subk
				invoke _aes_dbl_be128

				addr_stack @a0, frame.last
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.last
				t0 = 0x80
				mem8[a0] = t0
				addr_stack @a1, frame.last
				addr_stack @a2, frame.subk
				invoke _aes_xor16
			else
				// n_blk = (len + 15) >> 4
				t0 = len_s
				t0 += 15
				t0 >>= 4
				mem64[stack + frame.n_blk] = t0

				// Process first n_blk - 1 full blocks
				t0 -= 1
				t0 <<= 4
				off = 0
				while off <u t0 do
					addr_stack @a0, frame.acc
					a2 = msg_p
					a2 += off
					t0 = mem64[a0]
					t1 = mem64[a2]
					t0 ^= t1
					mem64[a0] = t0
					t0 = mem64[a0 + 8]
					t1 = mem64[a2 + 8]
					t0 ^= t1
					mem64[a0 + 8] = t0

					a0 := key_p
					addr_stack @a1, frame.acc
					addr_stack @a2, frame.acc
					invoke encrypt_block

					off += 16
					t0 = mem64[stack + frame.n_blk]
					t0 -= 1
					t0 <<= 4
				end

				// Last block at off (remaining bytes = len_s - off, in 1..16)
				t1 = len_s
				t1 -= off
				if t1 == 16 then
					// Complete final block: M_last = M_n ^ K1
					addr_stack @a0, frame.last
					a1 = msg_p
					a1 += off
					addr_stack @a2, frame.subk
					invoke _aes_xor16
				else
					// Incomplete final block: K2 = dbl(K1), pad with 0x80 0x00...
					addr_stack @a0, frame.subk
					invoke _aes_dbl_be128

					addr_stack @a0, frame.last
					a1 = 16
					invoke ct.memzero

					addr_stack @a0, frame.last
					a1 = msg_p
					a1 += off
					a2 = len_s
					a2 -= off
					invoke _aes_copy

					addr_stack @a0, frame.last
					t1 = len_s
					t1 -= off
					t0 = 0x80
					mem8[a0 + t1] = t0

					addr_stack @a0, frame.last
					addr_stack @a1, frame.last
					addr_stack @a2, frame.subk
					invoke _aes_xor16
				end
			end

			addr_stack @a0, frame.acc
			addr_stack @a1, frame.acc
			addr_stack @a2, frame.last
			invoke _aes_xor16

			a0 := key_p
			addr_stack @a1, frame.acc
			a2 := tag_p
			invoke encrypt_block

			addr_stack @a0, frame.subk
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.acc
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.last
			a1 = 16
			invoke ct.memzero
		end
		ret
	end

// ---- Public: kw_wrap(k: *const AesKey, src: *const u8, len: usize, dst: *u8): (usize, bool) ----
// RFC 3394 AES Key Wrap. Returns (len + 8, true) on success, (0, false) on invalid args.
align 4
kw_wrap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, dst_p @ abi.s1, n_blk @ abi.s2, j_idx @ abi.s3, i_idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_a: u8[8], blk_b: u8[16], len_v: u64, src_v: u64), align 16
			key_p := a0
			mem64[stack + frame.src_v] = a1
			mem64[stack + frame.len_v] = a2
			dst_p := a3

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[stack + frame.len_v]
			t1 = t0
			t1 &= 7
			if t1 ~= 0 then
				rv0 = 0
			end
			if t0 <u 16 then
				rv0 = 0
			end
			a1 = mem64[stack + frame.src_v]
			if a1 == 0 then
				rv0 = 0
			end
			if dst_p == 0 then
				rv0 = 0
			end
			if rv0 == 0 then
				rv1 = 0
			else
				// Copy src[0..len-1] backwards to dst[8..len+7] (in-place safe!)
				a0 = dst_p
				a0 += 8
				t0 = mem64[stack + frame.len_v]
				while t0 >u 0 do
					t0 -= 1
					t1 = mem8[a1 + t0]
					mem8[a0 + t0] = t1
				end

				// A = 0xA6A6A6A6A6A6A6A6
				addr_stack @a0, frame.reg_a
				addr @a1, _aes_kw_aiv
				a2 = 8
				invoke _aes_copy

				n_blk = mem64[stack + frame.len_v]
				n_blk >>= 3

				j_idx = 0
				while j_idx <u 6 do
					i_idx = 1
					while i_idx <=u n_blk do
						// B[0..7] = A, B[8..15] = R[i] (dst + 8*i)
						addr_stack @a0, frame.blk_b
						addr_stack @a1, frame.reg_a
						t0 = mem64[a1]
						mem64[a0] = t0

						a1 = i_idx
						a1 <<= 3
						a1 += dst_p
						t0 = mem64[a1]
						mem64[a0 + 8] = t0

						a0 := key_p
						addr_stack @a1, frame.blk_b
						addr_stack @a2, frame.blk_b
						invoke encrypt_block

						// t = n_blk * j_idx + i_idx
						t0 = n_blk
						t0 *= j_idx
						t0 += i_idx

						// A = MSB64(B) ^ be64(t)
						addr_stack @a0, frame.reg_a
						addr_stack @a1, frame.blk_b
						a2 = 8
						while a2 >u 0 do
							a2 -= 1
							t1 = mem8[a1 + a2]
							a3 = t0
							a3 &= 0xff
							t1 ^= a3
							mem8[a0 + a2] = t1
							t0 >>= 8
						end

						// R[i] = LSB64(B)
						a0 = i_idx
						a0 <<= 3
						a0 += dst_p
						addr_stack @a1, frame.blk_b
						t0 = mem64[a1 + 8]
						mem64[a0] = t0

						i_idx += 1
					end
					j_idx += 1
				end

				// dst[0..7] = A
				a0 := dst_p
				addr_stack @a1, frame.reg_a
				a2 = 8
				invoke _aes_copy

				addr_stack @a0, frame.reg_a
				a1 = 8
				invoke ct.memzero
				addr_stack @a0, frame.blk_b
				a1 = 16
				invoke ct.memzero

				rv0 = mem64[stack + frame.len_v]
				rv0 += 8
				rv1 = 1
			end
		end
		ret
	end

// ---- Public: kw_unwrap(k: *const AesKey, src: *const u8, len: usize, dst: *u8): (usize, bool) ----
// RFC 3394 AES Key Unwrap with constant-time AIV check and plaintext wipe on failure.
align 4
kw_unwrap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, dst_p @ abi.s1, n_blk @ abi.s2, j_idx @ abi.s3, i_idx @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_a: u8[8], blk_b: u8[16], len_v: u64, src_v: u64), align 16
			key_p := a0
			mem64[stack + frame.src_v] = a1
			mem64[stack + frame.len_v] = a2
			dst_p := a3

			a0 := key_p
			invoke _aes_valid_key
			t0 = mem64[stack + frame.len_v]
			t1 = t0
			t1 &= 7
			if t1 ~= 0 then
				rv0 = 0
			end
			if t0 <u 24 then
				rv0 = 0
			end
			a1 = mem64[stack + frame.src_v]
			if a1 == 0 then
				rv0 = 0
			end
			if dst_p == 0 then
				rv0 = 0
			end
			if rv0 == 0 then
				rv1 = 0
			else
				// A = src[0..7]
				addr_stack @a0, frame.reg_a
				a2 = 8
				invoke _aes_copy

				// dst[0..len-9] = src[8..len-1] (forward copy, in-place safe)
				a0 := dst_p
				a1 = mem64[stack + frame.src_v]
				a1 += 8
				a2 = mem64[stack + frame.len_v]
				a2 -= 8
				invoke _aes_copy

				n_blk = mem64[stack + frame.len_v]
				n_blk >>= 3
				n_blk -= 1

				j_idx = 6
				while j_idx >u 0 do
					j_idx -= 1
					i_idx = n_blk
					while i_idx >u 0 do
						// t = n_blk * j_idx + i_idx
						t0 = n_blk
						t0 *= j_idx
						t0 += i_idx

						// B[0..7] = A ^ be64(t)
						addr_stack @a0, frame.blk_b
						addr_stack @a1, frame.reg_a
						a2 = 8
						while a2 >u 0 do
							a2 -= 1
							t1 = mem8[a1 + a2]
							a3 = t0
							a3 &= 0xff
							t1 ^= a3
							mem8[a0 + a2] = t1
							t0 >>= 8
						end

						// B[8..15] = R[i] (dst + 8*(i-1))
						addr_stack @a0, frame.blk_b
						a1 = i_idx
						a1 -= 1
						a1 <<= 3
						a1 += dst_p
						t0 = mem64[a1]
						mem64[a0 + 8] = t0

						a0 := key_p
						addr_stack @a1, frame.blk_b
						addr_stack @a2, frame.blk_b
						invoke decrypt_block

						// A = MSB64(B)
						addr_stack @a0, frame.reg_a
						addr_stack @a1, frame.blk_b
						t0 = mem64[a1]
						mem64[a0] = t0

						// R[i] = LSB64(B)
						a0 = i_idx
						a0 -= 1
						a0 <<= 3
						a0 += dst_p
						addr_stack @a1, frame.blk_b
						t0 = mem64[a1 + 8]
						mem64[a0] = t0

						i_idx -= 1
					end
				end

				// Constant-time AIV verification
				addr_stack @a0, frame.reg_a
				addr @a1, _aes_kw_aiv
				a2 = 8
				invoke ct.eq

				if rv0 == 0 then
					a0 := dst_p
					a1 = mem64[stack + frame.len_v]
					a1 -= 8
					invoke ct.memzero

					addr_stack @a0, frame.reg_a
					a1 = 8
					invoke ct.memzero
					addr_stack @a0, frame.blk_b
					a1 = 16
					invoke ct.memzero

					rv0 = 0
					rv1 = 0
				else
					addr_stack @a0, frame.reg_a
					a1 = 8
					invoke ct.memzero
					addr_stack @a0, frame.blk_b
					a1 = 16
					invoke ct.memzero

					rv0 = mem64[stack + frame.len_v]
					rv0 -= 8
					rv1 = 1
				end
			end
		end
		ret
	end

// ============================================================================
// Authenticated Encryption: RFC 3610 AES-CCM
// ============================================================================

// ---- Internal: _aes_ccm_validate(p: *const AesAeadParams) -> bool ----
align 4
_aes_ccm_validate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, align 16
			prm := a0
			a0 = mem64[prm + AesAeadParams.key]
			invoke _aes_valid_key
			if rv == 1 then
				// nonce_len in 7..13, tag_len even in 4..16
				t0 = mem64[prm + AesAeadParams.nonce_len]
				t1 = mem64[prm + AesAeadParams.tag_len]
				a1 = mem64[prm + AesAeadParams.nonce]
				a2 = mem64[prm + AesAeadParams.tag]
				if a1 == 0 then
					rv = 0
				end
				if a2 == 0 then
					rv = 0
				end
				if t0 <u 7 then
					rv = 0
				end
				if t0 >u 13 then
					rv = 0
				end
				if t1 <u 4 then
					rv = 0
				end
				if t1 >u 16 then
					rv = 0
				end
				a1 = t1
				a1 &= 1
				if a1 ~= 0 then
					rv = 0
				end
				if rv == 1 then
					// Check len fits in L = 15 - nonce_len bytes
					a1 = 15
					a1 -= t0
					t1 = mem64[prm + AesAeadParams.len]
					if a1 <u 8 then
						a2 := t1
						while a1 >u 0 do
							a2 >>= 8
							a1 -= 1
						end
						if a2 ~= 0 then
							rv = 0
						end
					end
					if rv == 1 then
						if t1 >u 0 then
							a1 = mem64[prm + AesAeadParams.src]
							a2 = mem64[prm + AesAeadParams.dst]
							if a1 == 0 then
								rv = 0
							end
							if a2 == 0 then
								rv = 0
							end
						end
						t0 = mem64[prm + AesAeadParams.aad_len]
						if t0 >u 0 then
							a1 = mem64[prm + AesAeadParams.aad]
							if a1 == 0 then
								rv = 0
							end
						end
					end
				end
			end
		end
		ret
	end

// ---- Internal: _aes_ccm_cbc_mac(p: *const AesAeadParams, pt: *const u8, tag_out: *u8) ----
align 4
_aes_ccm_cbc_mac:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, pt_p @ abi.s2, acc_p @ abi.s3, blk_p @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: u8[16], blk: u8[16], tag_out_v: u64, pos_v: u64, idx_v: u64), align 16
			prm := a0
			pt_p := a1
			mem64[stack + frame.tag_out_v] = a2
			key_p = mem64[prm + AesAeadParams.key]
			addr_stack @acc_p, frame.acc
			addr_stack @blk_p, frame.blk

			// Format B_0 in acc
			a0 := acc_p
			a1 = 16
			invoke ct.memzero

			// flags = (aad_len > 0 ? 64 : 0) | (((tag_len - 2) / 2) << 3) | (L - 1)
			t0 = mem64[prm + AesAeadParams.tag_len]
			t0 -= 2
			t0 >>= 1
			t0 <<= 3
			t1 = 15
			a0 = mem64[prm + AesAeadParams.nonce_len]
			t1 -= a0
			t1 -= 1
			t0 |= t1
			a1 = mem64[prm + AesAeadParams.aad_len]
			if a1 >u 0 then
				t0 |= 64
			end
			mem8[acc_p] = t0

			// B_0[1 .. nonce_len] = nonce
			a0 = acc_p
			a0 += 1
			a1 = mem64[prm + AesAeadParams.nonce]
			a2 = mem64[prm + AesAeadParams.nonce_len]
			invoke _aes_copy

			// B_0[16-L .. 15] = big-endian len in L bytes
			a0 = 15
			a1 = mem64[prm + AesAeadParams.nonce_len]
			a0 -= a1
			t0 = mem64[prm + AesAeadParams.len]
			a2 = 16
			while a0 >u 0 do
				a2 -= 1
				t1 = t0
				t1 &= 0xff
				mem8[acc_p + a2] = t1
				t0 >>= 8
				a0 -= 1
			end

			// X_1 = AES_Enc(k, B_0)
			a0 := key_p
			a1 := acc_p
			a2 := acc_p
			invoke encrypt_block

			// Process AAD if aad_len > 0
			a3 = mem64[prm + AesAeadParams.aad_len]
			if a3 >u 0 then
				a0 := blk_p
				a1 = 16
				invoke ct.memzero

				a3 = mem64[prm + AesAeadParams.aad_len]
				t0 = 0xff00
				if a3 <u t0 then
					t0 = a3
					t0 >>= 8
					mem8[blk_p] = t0
					t0 = a3
					t0 &= 0xff
					mem8[blk_p + 1] = t0
					t0 = 2
				else
					t1 = 1
					t1 <<= 32
					if a3 <u t1 then
						t0 = 0xff
						mem8[blk_p] = t0
						t0 = 0xfe
						mem8[blk_p + 1] = t0
						t0 = a3
						t0 >>= 24
						mem8[blk_p + 2] = t0
						t0 = a3
						t0 >>= 16
						t0 &= 0xff
						mem8[blk_p + 3] = t0
						t0 = a3
						t0 >>= 8
						t0 &= 0xff
						mem8[blk_p + 4] = t0
						t0 = a3
						t0 &= 0xff
						mem8[blk_p + 5] = t0
						t0 = 6
					else
						t0 = 0xff
						mem8[blk_p] = t0
						mem8[blk_p + 1] = t0
						a1 = 10
						t1 := a3
						while a1 >u 2 do
							a1 -= 1
							t0 = t1
							t0 &= 0xff
							mem8[blk_p + a1] = t0
							t1 >>= 8
						end
						t0 = 10
					end
				end
				mem64[stack + frame.pos_v] = t0

				t0 = 0
				mem64[stack + frame.idx_v] = t0
				while t0 <u a3 do
					a1 = mem64[prm + AesAeadParams.aad]
					t1 = mem8[a1 + t0]
					a2 = mem64[stack + frame.pos_v]
					mem8[blk_p + a2] = t1
					a2 += 1
					t0 += 1
					mem64[stack + frame.idx_v] = t0
					if a2 == 16 then
						t0 = mem64[acc_p]
						t1 = mem64[blk_p]
						t0 ^= t1
						mem64[acc_p] = t0
						t0 = mem64[acc_p + 8]
						t1 = mem64[blk_p + 8]
						t0 ^= t1
						mem64[acc_p + 8] = t0

						a0 := key_p
						a1 := acc_p
						a2 := acc_p
						invoke encrypt_block

						a0 := blk_p
						a1 = 16
						invoke ct.memzero
						a2 = 0
					end
					mem64[stack + frame.pos_v] = a2
					t0 = mem64[stack + frame.idx_v]
					a3 = mem64[prm + AesAeadParams.aad_len]
				end

				a2 = mem64[stack + frame.pos_v]
				if a2 >u 0 then
					a0 := acc_p
					a1 := acc_p
					a2 := blk_p
					invoke _aes_xor16

					a0 := key_p
					a1 := acc_p
					a2 := acc_p
					invoke encrypt_block
				end
			end

			// Process plaintext blocks
			t0 = 0
			mem64[stack + frame.idx_v] = t0
			a3 = mem64[prm + AesAeadParams.len]
			while t0 <u a3 do
				a0 := blk_p
				a1 = 16
				invoke ct.memzero

				t0 = mem64[stack + frame.idx_v]
				a3 = mem64[prm + AesAeadParams.len]
				a2 = a3
				a2 -= t0
				if a2 >u 16 then
					a2 = 16
				end
				a0 := blk_p
				a1 = pt_p
				a1 += t0
				while a2 >u 0 do
					t0 = mem8[a1]
					mem8[a0] = t0
					a0 += 1
					a1 += 1
					a2 -= 1
				end

				t0 = mem64[acc_p]
				t1 = mem64[blk_p]
				t0 ^= t1
				mem64[acc_p] = t0
				t0 = mem64[acc_p + 8]
				t1 = mem64[blk_p + 8]
				t0 ^= t1
				mem64[acc_p + 8] = t0

				a0 := key_p
				a1 := acc_p
				a2 := acc_p
				invoke encrypt_block

				t0 = mem64[stack + frame.idx_v]
				t0 += 16
				mem64[stack + frame.idx_v] = t0
				a3 = mem64[prm + AesAeadParams.len]
			end

			a0 = mem64[stack + frame.tag_out_v]
			a1 := acc_p
			a2 = 16
			invoke _aes_copy

			a0 := acc_p
			a1 = 16
			invoke ct.memzero
			a0 := blk_p
			a1 = 16
			invoke ct.memzero
		end
		ret
	end

// ---- Internal: _aes_ccm_ctr(p: *const AesAeadParams, s0_out: *u8) ----
align 4
_aes_ccm_ctr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, ctr_p @ abi.s2, off @ abi.s3, len_s @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctr: u8[16], ks: u8[16], l_start: u64), align 16
			prm := a0
			key_p = mem64[prm + AesAeadParams.key]
			len_s = mem64[prm + AesAeadParams.len]
			addr_stack @ctr_p, frame.ctr
			mem64[stack + frame.l_start] = a1

			// Format A_0
			a0 := ctr_p
			a1 = 16
			invoke ct.memzero

			a2 = mem64[prm + AesAeadParams.nonce_len]
			t0 = 14
			t0 -= a2
			mem8[ctr_p] = t0

			a0 = ctr_p
			a0 += 1
			a1 = mem64[prm + AesAeadParams.nonce]
			invoke _aes_copy

			// S_0 = AES_Enc(k, A_0) -> s0_out
			a0 := key_p
			a1 := ctr_p
			a2 = mem64[stack + frame.l_start]
			invoke encrypt_block

			// l_start = 1 + nonce_len (first byte of L-byte counter field)
			t0 = mem64[prm + AesAeadParams.nonce_len]
			t0 += 1
			mem64[stack + frame.l_start] = t0

			off = 0
			while off <u len_s do
				// Increment L-byte big-endian counter in ctr[l_start .. 15]
				a3 = 16
				a2 = mem64[stack + frame.l_start]
				t0 = 1
				while a3 >u a2 do
					a3 -= 1
					t1 = mem8[ctr_p + a3]
					t1 += t0
					t0 = t1
					t0 >>= 8
					t1 &= 0xff
					mem8[ctr_p + a3] = t1
				end

				a0 := key_p
				a1 := ctr_p
				addr_stack @a2, frame.ks
				invoke encrypt_block

				a3 = len_s
				a3 -= off
				if a3 >u 16 then
					a3 = 16
				end
				a0 = mem64[prm + AesAeadParams.src]
				a0 += off
				a1 = mem64[prm + AesAeadParams.dst]
				a1 += off
				addr_stack @a2, frame.ks
				off += a3
				while a3 >u 0 do
					t0 = mem8[a0]
					t1 = mem8[a2]
					t0 ^= t1
					mem8[a1] = t0
					a0 += 1
					a1 += 1
					a2 += 1
					a3 -= 1
				end
			end

			a0 := ctr_p
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.ks
			a1 = 16
			invoke ct.memzero
		end
		ret
	end

// ---- Public: ccm_seal(p: *const AesAeadParams): bool ----
align 4
ccm_seal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, mac_p @ abi.s1, s0_p @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(mac_b: u8[16], s0_b: u8[16]), align 16
			prm := a0
			addr_stack @mac_p, frame.mac_b
			addr_stack @s0_p, frame.s0_b

			invoke _aes_ccm_validate
			if rv == 0 then
				rv = 0
			else
				// Compute CBC-MAC over plaintext FIRST (in-place safe!)
				a0 := prm
				a1 = mem64[prm + AesAeadParams.src]
				a2 := mac_p
				invoke _aes_ccm_cbc_mac

				// CTR encrypt src -> dst and compute S_0
				a0 := prm
				a1 := s0_p
				invoke _aes_ccm_ctr

				// tag[0..tag_len-1] = mac ^ S_0
				a0 = mem64[prm + AesAeadParams.tag]
				a1 = mem64[prm + AesAeadParams.tag_len]
				a2 = 0
				while a2 <u a1 do
					t0 = mem8[mac_p + a2]
					t1 = mem8[s0_p + a2]
					t0 ^= t1
					mem8[a0 + a2] = t0
					a2 += 1
				end

				a0 := mac_p
				a1 = 16
				invoke ct.memzero
				a0 := s0_p
				a1 = 16
				invoke ct.memzero
				rv = 1
			end
		end
		ret
	end

// ---- Public: ccm_open(p: *const AesAeadParams): bool ----
align 4
ccm_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, mac_p @ abi.s1, s0_p @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(mac_b: u8[16], s0_b: u8[16]), align 16
			prm := a0
			addr_stack @mac_p, frame.mac_b
			addr_stack @s0_p, frame.s0_b

			invoke _aes_ccm_validate
			if rv == 0 then
				rv = 0
			else
				// CTR decrypt src -> dst and compute S_0
				a0 := prm
				a1 := s0_p
				invoke _aes_ccm_ctr

				// Compute CBC-MAC over decrypted plaintext dst
				a0 := prm
				a1 = mem64[prm + AesAeadParams.dst]
				a2 := mac_p
				invoke _aes_ccm_cbc_mac

				// expected_tag = mac ^ S_0 (into mac_p)
				a0 := mac_p
				a1 := mac_p
				a2 := s0_p
				invoke _aes_xor16

				// Constant-time tag verification
				a0 := mac_p
				a1 = mem64[prm + AesAeadParams.tag]
				a2 = mem64[prm + AesAeadParams.tag_len]
				invoke ct.eq

				if rv == 0 then
					a0 = mem64[prm + AesAeadParams.dst]
					a1 = mem64[prm + AesAeadParams.len]
					invoke ct.memzero

					a0 := mac_p
					a1 = 16
					invoke ct.memzero
					a0 := s0_p
					a1 = 16
					invoke ct.memzero
					rv = 0
				else
					a0 := mac_p
					a1 = 16
					invoke ct.memzero
					a0 := s0_p
					a1 = 16
					invoke ct.memzero
					rv = 1
				end
			end
		end
		ret
	end

// ============================================================================
// Authenticated Encryption: RFC 8452 AES-GCM-SIV (AES-128 & AES-256 + POLYVAL)
// ============================================================================

// ---- Internal: _aes_polyval_mul(acc: *u8, h: *const u8) ----
// Computes acc = dot(acc, h) = acc * h * x^{-128} mod (x^128 + x^127 + x^126 + x^121 + 1).
// Branchless Montgomery GF(2^128) multiplication in little-endian bit/byte order.
align 4
_aes_polyval_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let alo @ abi.s0, ahi @ abi.s1, zlo @ abi.s2, zhi @ abi.s3, poly @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc_v: u64, blo: u64, bhi: u64), align 16
			mem64[stack + frame.acc_v] = a0
			alo = mem64[a0]
			ahi = mem64[a0 + 8]
			t0 = mem64[a1]
			mem64[stack + frame.blo] = t0
			t0 = mem64[a1 + 8]
			mem64[stack + frame.bhi] = t0

			zlo = 0
			zhi = 0
			poly = 0xe1
			poly <<= 56

			a3 = 128
			while a3 >u 0 do
				// bit = alo & 1; shift (ahi, alo) right by 1
				a2 = alo
				a2 &= 1
				t0 = ahi
				t0 <<= 63
				alo >>= 1
				alo |= t0
				ahi >>= 1

				// mask = 0 - bit; z ^= b & mask
				a0 = 0
				a0 -= a2
				t0 = mem64[stack + frame.blo]
				t0 &= a0
				zlo ^= t0
				t0 = mem64[stack + frame.bhi]
				t0 &= a0
				zhi ^= t0

				// Montgomery step: divide z by x mod P(x)
				a1 = zlo
				a1 &= 1
				t0 = zhi
				t0 <<= 63
				zlo >>= 1
				zlo |= t0
				zhi >>= 1

				a0 = 0
				a0 -= a1
				a0 &= poly
				zhi ^= a0

				a3 -= 1
			end

			a0 = mem64[stack + frame.acc_v]
			mem64[a0] = zlo
			mem64[a0 + 8] = zhi
		end
		ret
	end

// ---- Internal: _aes_polyval_update(acc: *u8, h: *const u8, data: *const u8, len: usize) ----
align 4
_aes_polyval_update:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let acc_p @ abi.s0, h_p @ abi.s1, data_p @ abi.s2, len_s @ abi.s3, off @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(blk: u8[16]), align 16
			acc_p := a0
			h_p := a1
			data_p := a2
			len_s := a3

			off = 0
			while off <u len_s do
				addr_stack @a0, frame.blk
				a1 = 16
				invoke ct.memzero

				a2 = len_s
				a2 -= off
				if a2 >u 16 then
					a2 = 16
				end
				addr_stack @a0, frame.blk
				a1 = data_p
				a1 += off
				while a2 >u 0 do
					t0 = mem8[a1]
					mem8[a0] = t0
					a0 += 1
					a1 += 1
					a2 -= 1
				end

				addr_stack @a2, frame.blk
				t0 = mem64[acc_p]
				t1 = mem64[a2]
				t0 ^= t1
				mem64[acc_p] = t0
				t0 = mem64[acc_p + 8]
				t1 = mem64[a2 + 8]
				t0 ^= t1
				mem64[acc_p + 8] = t0

				a0 := acc_p
				a1 := h_p
				invoke _aes_polyval_mul

				off += 16
			end

			addr_stack @a0, frame.blk
			a1 = 16
			invoke ct.memzero
		end
		ret
	end

// ---- Internal: _aes_gcm_siv_derive(kgk: *const AesKey, nonce12: *const u8, auth_key_out: *u8, enc_key_out: *AesKey) ----
align 4
_aes_gcm_siv_derive:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let kgk_p @ abi.s0, auth_p @ abi.s1, enc_p @ abi.s2, blk_p @ abi.s3, cnt @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(blk: u8[16], out_b: u8[16], raw_k: u8[32], n_blocks: u64), align 16
			kgk_p := a0
			auth_p := a2
			enc_p := a3
			addr_stack @blk_p, frame.blk

			// blk[4..15] = nonce[0..11]
			a0 = blk_p
			a0 += 4
			a2 = 12
			invoke _aes_copy

			// AES-128: 4 blocks (2 auth + 2 enc); AES-256: 6 blocks (2 auth + 4 enc)
			t0 = mem32[kgk_p + AesKey.rounds]
			if t0 == 10 then
				t0 = 4
			else
				t0 = 6
			end
			mem64[stack + frame.n_blocks] = t0

			cnt = 0
			while cnt <u t0 do
				// blk[0..3] = le32(cnt)
				mem32[blk_p] = cnt:32

				a0 := kgk_p
				a1 := blk_p
				addr_stack @a2, frame.out_b
				invoke encrypt_block

				if cnt <u 2 then
					a0 = cnt
					a0 <<= 3
					a0 += auth_p
				else
					a0 = cnt
					a0 -= 2
					a0 <<= 3
					addr_stack @a1, frame.raw_k
					a0 += a1
				end
				addr_stack @a1, frame.out_b
				t0 = mem64[a1]
				mem64[a0] = t0

				cnt += 1
				t0 = mem64[stack + frame.n_blocks]
			end

			t0 = mem64[stack + frame.n_blocks]
			if t0 == 4 then
				a0 := enc_p
				addr_stack @a1, frame.raw_k
				invoke init_128
			else
				a0 := enc_p
				addr_stack @a1, frame.raw_k
				invoke init_256
			end

			a0 := blk_p
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.out_b
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.raw_k
			a1 = 32
			invoke ct.memzero
		end
		ret
	end

// ---- Internal: _aes_gcm_siv_polyval_msg(auth_key: *const u8, p: *const AesAeadParams, pt: *const u8, s_out: *u8) ----
align 4
_aes_gcm_siv_polyval_msg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let auth_p @ abi.s0, prm @ abi.s1, pt_p @ abi.s2, s_p @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(lens: u8[16]), align 16
			auth_p := a0
			prm := a1
			pt_p := a2
			s_p := a3

			a0 := s_p
			a1 = 16
			invoke ct.memzero

			// POLYVAL over AAD
			a0 := s_p
			a1 := auth_p
			a2 = mem64[prm + AesAeadParams.aad]
			a3 = mem64[prm + AesAeadParams.aad_len]
			invoke _aes_polyval_update

			// POLYVAL over plaintext
			a0 := s_p
			a1 := auth_p
			a2 := pt_p
			a3 = mem64[prm + AesAeadParams.len]
			invoke _aes_polyval_update

			// Length block: le64(aad_len * 8) || le64(len * 8)
			addr_stack @a0, frame.lens
			t0 = mem64[prm + AesAeadParams.aad_len]
			t0 <<= 3
			mem64[a0] = t0
			t0 = mem64[prm + AesAeadParams.len]
			t0 <<= 3
			mem64[a0 + 8] = t0

			a0 := s_p
			a1 := s_p
			addr_stack @a2, frame.lens
			invoke _aes_xor16

			a0 := s_p
			a1 := auth_p
			invoke _aes_polyval_mul

			// XOR nonce[0..11] into s[0..11], clear MSB of s[15]
			a0 = mem64[prm + AesAeadParams.nonce]
			a1 = 0
			while a1 <u 12 do
				t0 = mem8[s_p + a1]
				t1 = mem8[a0 + a1]
				t0 ^= t1
				mem8[s_p + a1] = t0
				a1 += 1
			end
			t0 = mem8[s_p + 15]
			t0 &= 0x7f
			mem8[s_p + 15] = t0

			addr_stack @a0, frame.lens
			a1 = 16
			invoke ct.memzero
		end
		ret
	end

// ---- Internal: _aes_gcm_siv_ctr(enc_key: *const AesKey, tag16: *const u8, p: *const AesAeadParams) ----
align 4
_aes_gcm_siv_ctr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let enc_p @ abi.s0, prm @ abi.s1, ctr_p @ abi.s2, off @ abi.s3, len_s @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctr: u8[16], ks: u8[16]), align 16
			enc_p := a0
			prm := a2
			len_s = mem64[prm + AesAeadParams.len]
			addr_stack @ctr_p, frame.ctr

			// ctr = tag16 with bit 127 (ctr[15] |= 0x80) set
			a0 := ctr_p
			a2 = 16
			invoke _aes_copy
			t0 = mem8[ctr_p + 15]
			t0 |= 0x80
			mem8[ctr_p + 15] = t0

			off = 0
			while off <u len_s do
				a0 := enc_p
				a1 := ctr_p
				addr_stack @a2, frame.ks
				invoke encrypt_block

				// Increment 32-bit little-endian counter ctr[0..3] wrapping mod 2^32
				t0 = mem32[ctr_p]
				t0:32 += 1
				mem32[ctr_p] = t0:32

				a3 = len_s
				a3 -= off
				if a3 >u 16 then
					a3 = 16
				end
				a0 = mem64[prm + AesAeadParams.src]
				a0 += off
				a1 = mem64[prm + AesAeadParams.dst]
				a1 += off
				addr_stack @a2, frame.ks
				off += a3
				while a3 >u 0 do
					t0 = mem8[a0]
					t1 = mem8[a2]
					t0 ^= t1
					mem8[a1] = t0
					a0 += 1
					a1 += 1
					a2 += 1
					a3 -= 1
				end
			end

			a0 := ctr_p
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.ks
			a1 = 16
			invoke ct.memzero
		end
		ret
	end

// ---- Public: gcm_siv_seal(p: *const AesAeadParams): bool ----
// RFC 8452 AES-128-GCM-SIV / AES-256-GCM-SIV (12-byte nonce, 16-byte tag).
align 4
gcm_siv_seal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, kgk_p @ abi.s1, enc_p @ abi.s2

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(enc_k: AesKey, auth_k: u8[16], s_blk: u8[16], tag_b: u8[16]), align 16
			prm := a0
			kgk_p = mem64[prm + AesAeadParams.key]
			addr_stack @enc_p, frame.enc_k

			// Validate key (AES-128 or AES-256 only), nonce_len == 12, tag_len == 16
			if kgk_p == 0 then
				rv = 0
			else
				t0 = mem32[kgk_p + AesKey.rounds]
				if t0 ~= 10 then
					if t0 ~= 14 then
						rv = 0
					else
						rv = 1
					end
				else
					rv = 1
				end
			end
			if rv == 1 then
				t0 = mem64[prm + AesAeadParams.nonce_len]
				t1 = mem64[prm + AesAeadParams.tag_len]
				a1 = mem64[prm + AesAeadParams.nonce]
				a2 = mem64[prm + AesAeadParams.tag]
				if t0 ~= 12 then
					rv = 0
				end
				if t1 ~= 16 then
					rv = 0
				end
				if a1 == 0 then
					rv = 0
				end
				if a2 == 0 then
					rv = 0
				end
				t0 = mem64[prm + AesAeadParams.len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.src]
					a2 = mem64[prm + AesAeadParams.dst]
					if a1 == 0 then
						rv = 0
					end
					if a2 == 0 then
						rv = 0
					end
				end
				t0 = mem64[prm + AesAeadParams.aad_len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.aad]
					if a1 == 0 then
						rv = 0
					end
				end
			end

			if rv == 1 then
				a0 := kgk_p
				a1 = mem64[prm + AesAeadParams.nonce]
				addr_stack @a2, frame.auth_k
				a3 := enc_p
				invoke _aes_gcm_siv_derive

				// Compute S and tag_b over plaintext FIRST (in-place safe!)
				addr_stack @a0, frame.auth_k
				a1 := prm
				a2 = mem64[prm + AesAeadParams.src]
				addr_stack @a3, frame.s_blk
				invoke _aes_gcm_siv_polyval_msg

				a0 := enc_p
				addr_stack @a1, frame.s_blk
				addr_stack @a2, frame.tag_b
				invoke encrypt_block

				// CTR encrypt src -> dst
				a0 := enc_p
				addr_stack @a1, frame.tag_b
				a2 := prm
				invoke _aes_gcm_siv_ctr

				// Copy tag_b -> p.tag
				a0 = mem64[prm + AesAeadParams.tag]
				addr_stack @a1, frame.tag_b
				a2 = 16
				invoke _aes_copy

				// Zero sensitive derived keys & buffers
				a0 := enc_p
				a1 = AesKey.SIZE
				invoke ct.memzero
				addr_stack @a0, frame.auth_k
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.s_blk
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.tag_b
				a1 = 16
				invoke ct.memzero
				rv = 1
			end
		end
		ret
	end

// ---- Public: gcm_siv_open(p: *const AesAeadParams): bool ----
align 4
gcm_siv_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, kgk_p @ abi.s1, enc_p @ abi.s2

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(enc_k: AesKey, auth_k: u8[16], s_blk: u8[16], tag_b: u8[16]), align 16
			prm := a0
			kgk_p = mem64[prm + AesAeadParams.key]
			addr_stack @enc_p, frame.enc_k

			if kgk_p == 0 then
				rv = 0
			else
				t0 = mem32[kgk_p + AesKey.rounds]
				if t0 ~= 10 then
					if t0 ~= 14 then
						rv = 0
					else
						rv = 1
					end
				else
					rv = 1
				end
			end
			if rv == 1 then
				t0 = mem64[prm + AesAeadParams.nonce_len]
				t1 = mem64[prm + AesAeadParams.tag_len]
				a1 = mem64[prm + AesAeadParams.nonce]
				a2 = mem64[prm + AesAeadParams.tag]
				if t0 ~= 12 then
					rv = 0
				end
				if t1 ~= 16 then
					rv = 0
				end
				if a1 == 0 then
					rv = 0
				end
				if a2 == 0 then
					rv = 0
				end
				t0 = mem64[prm + AesAeadParams.len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.src]
					a2 = mem64[prm + AesAeadParams.dst]
					if a1 == 0 then
						rv = 0
					end
					if a2 == 0 then
						rv = 0
					end
				end
				t0 = mem64[prm + AesAeadParams.aad_len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.aad]
					if a1 == 0 then
						rv = 0
					end
				end
			end

			if rv == 1 then
				a0 := kgk_p
				a1 = mem64[prm + AesAeadParams.nonce]
				addr_stack @a2, frame.auth_k
				a3 := enc_p
				invoke _aes_gcm_siv_derive

				// CTR decrypt src -> dst using p.tag
				a0 := enc_p
				a1 = mem64[prm + AesAeadParams.tag]
				a2 := prm
				invoke _aes_gcm_siv_ctr

				// Recompute expected tag over decrypted plaintext dst
				addr_stack @a0, frame.auth_k
				a1 := prm
				a2 = mem64[prm + AesAeadParams.dst]
				addr_stack @a3, frame.s_blk
				invoke _aes_gcm_siv_polyval_msg

				a0 := enc_p
				addr_stack @a1, frame.s_blk
				addr_stack @a2, frame.tag_b
				invoke encrypt_block

				// Constant-time tag verification
				addr_stack @a0, frame.tag_b
				a1 = mem64[prm + AesAeadParams.tag]
				a2 = 16
				invoke ct.eq

				if rv == 0 then
					a0 = mem64[prm + AesAeadParams.dst]
					a1 = mem64[prm + AesAeadParams.len]
					invoke ct.memzero
					a0 := enc_p
					a1 = AesKey.SIZE
					invoke ct.memzero
					addr_stack @a0, frame.auth_k
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.s_blk
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.tag_b
					a1 = 16
					invoke ct.memzero
					rv = 0
				else
					a0 := enc_p
					a1 = AesKey.SIZE
					invoke ct.memzero
					addr_stack @a0, frame.auth_k
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.s_blk
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.tag_b
					a1 = 16
					invoke ct.memzero
					rv = 1
				end
			end
		end
		ret
	end

// ============================================================================
// Authenticated Encryption: RFC 7253 AES-OCB3
// ============================================================================

// ---- Internal: _aes_ocb3_l_ntz(l0: *const u8, idx: u64, out16: *u8) ----
// Computes L_{ntz(idx)} into out16 (idx >= 1).
align 4
_aes_ocb3_l_ntz:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let out_p @ abi.s0, val @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			out_p := a2
			val := a1
			a1 := a0
			a0 := out_p
			a2 = 16
			invoke _aes_copy

			t0 = val
			t0 &= 1
			while t0 == 0 do
				a0 := out_p
				invoke _aes_dbl_be128
				val >>= 1
				t0 = val
				t0 &= 1
			end
		end
		ret
	end

// ---- Internal: _aes_ocb3_init_offset(k: *const AesKey, p: *const AesAeadParams, offset_out: *u8) ----
align 4
_aes_ocb3_init_offset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, prm @ abi.s1, out_p @ abi.s2, nblk_p @ abi.s3, str_p @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nblk: u8[16], stretch: u8[24], bottom_v: u64), align 16
			key_p := a0
			prm := a1
			out_p := a2
			addr_stack @nblk_p, frame.nblk
			addr_stack @str_p, frame.stretch

			// Nonce = num2str(TAGLEN mod 128, 7) || zeros || 1 || N
			a0 := nblk_p
			a1 = 16
			invoke ct.memzero

			t0 = mem64[prm + AesAeadParams.tag_len]
			t0 &= 15
			t0 <<= 4
			mem8[nblk_p] = t0

			t1 = 15
			a2 = mem64[prm + AesAeadParams.nonce_len]
			t1 -= a2
			t0 = mem8[nblk_p + t1]
			t0 |= 1
			mem8[nblk_p + t1] = t0

			a0 = 16
			a0 -= a2
			a0 += nblk_p
			a1 = mem64[prm + AesAeadParams.nonce]
			invoke _aes_copy

			t0 = mem8[nblk_p + 15]
			t1 = t0
			t1 &= 0x3f
			mem64[stack + frame.bottom_v] = t1
			t0 &= 0xc0
			mem8[nblk_p + 15] = t0

			// Ktop = AES_Enc(k, Nonce) -> stretch[0..15]
			a0 := key_p
			a1 := nblk_p
			a2 := str_p
			invoke encrypt_block

			// Stretch[16..23] = Ktop[0..7] ^ Ktop[1..8]
			a0 = 0
			while a0 <u 8 do
				t0 = mem8[str_p + a0]
				a1 = a0
				a1 += 1
				t1 = mem8[str_p + a1]
				t0 ^= t1
				a1 = a0
				a1 += 16
				mem8[str_p + a1] = t0
				a0 += 1
			end

			// Offset_0 = Stretch[bottom .. bottom + 127]
			a3 = mem64[stack + frame.bottom_v]
			a1 = a3
			a1 >>= 3
			a2 = a3
			a2 &= 7
			if a2 == 0 then
				a0 := out_p
				a1 += str_p
				a2 = 16
				invoke _aes_copy
			else
				a0 = 0
				while a0 <u 16 do
					t0 = mem8[str_p + a1]
					a3 := a2
					while a3 >u 0 do
						t0 <<= 1
						a3 -= 1
					end
					a1 += 1
					t1 = mem8[str_p + a1]
					a3 = 8
					a3 -= a2
					while a3 >u 0 do
						t1 >>= 1
						a3 -= 1
					end
					t0 |= t1
					t0 &= 0xff
					mem8[out_p + a0] = t0
					a0 += 1
				end
			end

			a0 := nblk_p
			a1 = 16
			invoke ct.memzero
			a0 := str_p
			a1 = 24
			invoke ct.memzero
			t0 = 0
			mem64[stack + frame.bottom_v] = t0
		end
		ret
	end

// ---- Internal: _aes_ocb3_hash(k: *const AesKey, p: *const AesAeadParams, l_star: *const u8, out16: *u8) ----
align 4
_aes_ocb3_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let key_p @ abi.s0, prm @ abi.s1, out_p @ abi.s2, idx @ abi.s3, m_blk @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off_b: u8[16], l0_b: u8[16], li_b: u8[16], tmp: u8[16], lstar_v: u64), align 16
			key_p := a0
			prm := a1
			mem64[stack + frame.lstar_v] = a2
			out_p := a3

			// Sum = 0, Offset = 0
			a0 := out_p
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.off_b
			a1 = 16
			invoke ct.memzero

			// L_0 = double(double(L_*))
			addr_stack @a0, frame.l0_b
			a1 = mem64[stack + frame.lstar_v]
			a2 = 16
			invoke _aes_copy
			addr_stack @a0, frame.l0_b
			invoke _aes_dbl_be128
			addr_stack @a0, frame.l0_b
			invoke _aes_dbl_be128

			m_blk = mem64[prm + AesAeadParams.aad_len]
			m_blk >>= 4
			idx = 1
			while idx <=u m_blk do
				addr_stack @a0, frame.l0_b
				a1 := idx
				addr_stack @a2, frame.li_b
				invoke _aes_ocb3_l_ntz

				addr_stack @a0, frame.off_b
				addr_stack @a2, frame.li_b
				t0 = mem64[a0]
				t1 = mem64[a2]
				t0 ^= t1
				mem64[a0] = t0
				t0 = mem64[a0 + 8]
				t1 = mem64[a2 + 8]
				t0 ^= t1
				mem64[a0 + 8] = t0

				a1 = idx
				a1 -= 1
				a1 <<= 4
				t0 = mem64[prm + AesAeadParams.aad]
				a1 += t0
				addr_stack @a2, frame.tmp
				t0 = mem64[a1]
				t1 = mem64[a0]
				t0 ^= t1
				mem64[a2] = t0
				t0 = mem64[a1 + 8]
				t1 = mem64[a0 + 8]
				t0 ^= t1
				mem64[a2 + 8] = t0

				a0 := key_p
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.tmp
				invoke encrypt_block

				addr_stack @a2, frame.tmp
				t0 = mem64[out_p]
				t1 = mem64[a2]
				t0 ^= t1
				mem64[out_p] = t0
				t0 = mem64[out_p + 8]
				t1 = mem64[a2 + 8]
				t0 ^= t1
				mem64[out_p + 8] = t0

				idx += 1
			end

			// Partial final AAD block if rem > 0
			t0 = mem64[prm + AesAeadParams.aad_len]
			t0 &= 15
			if t0 >u 0 then
				addr_stack @a0, frame.off_b
				addr_stack @a1, frame.off_b
				a2 = mem64[stack + frame.lstar_v]
				invoke _aes_xor16

				addr_stack @a0, frame.tmp
				a1 = 16
				invoke ct.memzero

				a1 = m_blk
				a1 <<= 4
				t0 = mem64[prm + AesAeadParams.aad]
				a1 += t0
				addr_stack @a0, frame.tmp
				a2 = mem64[prm + AesAeadParams.aad_len]
				a2 &= 15
				invoke _aes_copy

				addr_stack @a0, frame.tmp
				a2 = mem64[prm + AesAeadParams.aad_len]
				a2 &= 15
				t0 = 0x80
				mem8[a0 + a2] = t0

				addr_stack @a0, frame.tmp
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.off_b
				invoke _aes_xor16

				a0 := key_p
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.tmp
				invoke encrypt_block

				a0 := out_p
				a1 := out_p
				addr_stack @a2, frame.tmp
				invoke _aes_xor16
			end

			addr_stack @a0, frame.off_b
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.l0_b
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.li_b
			a1 = 16
			invoke ct.memzero
			addr_stack @a0, frame.tmp
			a1 = 16
			invoke ct.memzero
		end
		ret
	end

// ---- Public: ocb3_seal(p: *const AesAeadParams): bool ----
// RFC 7253 AES-OCB3 (nonce_len 1..15, tag_len 1..16, any AesKey).
align 4
ocb3_seal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, off_p @ abi.s2, idx @ abi.s3, m_blk @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lstar: u8[16], ldol: u8[16], l0_b: u8[16], li_b: u8[16], off_b: u8[16], csum: u8[16], tmp: u8[16], pad_b: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesAeadParams.key]
			addr_stack @off_p, frame.off_b

			a0 := key_p
			invoke _aes_valid_key
			if rv == 1 then
				t0 = mem64[prm + AesAeadParams.nonce_len]
				t1 = mem64[prm + AesAeadParams.tag_len]
				a1 = mem64[prm + AesAeadParams.nonce]
				a2 = mem64[prm + AesAeadParams.tag]
				if a1 == 0 then
					rv = 0
				end
				if a2 == 0 then
					rv = 0
				end
				if t0 <u 1 then
					rv = 0
				end
				if t0 >u 15 then
					rv = 0
				end
				if t1 <u 1 then
					rv = 0
				end
				if t1 >u 16 then
					rv = 0
				end
				t0 = mem64[prm + AesAeadParams.len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.src]
					a2 = mem64[prm + AesAeadParams.dst]
					if a1 == 0 then
						rv = 0
					end
					if a2 == 0 then
						rv = 0
					end
				end
				t0 = mem64[prm + AesAeadParams.aad_len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.aad]
					if a1 == 0 then
						rv = 0
					end
				end
			end

			if rv == 1 then
				// L_* = Enc(k, 0^128), L_$ = dbl(L_*), L_0 = dbl(L_$)
				addr_stack @a0, frame.csum
				a1 = 16
				invoke ct.memzero

				a0 := key_p
				addr_stack @a1, frame.csum
				addr_stack @a2, frame.lstar
				invoke encrypt_block

				addr_stack @a0, frame.ldol
				addr_stack @a1, frame.lstar
				a2 = 16
				invoke _aes_copy
				addr_stack @a0, frame.ldol
				invoke _aes_dbl_be128

				addr_stack @a0, frame.l0_b
				addr_stack @a1, frame.ldol
				a2 = 16
				invoke _aes_copy
				addr_stack @a0, frame.l0_b
				invoke _aes_dbl_be128

				// Offset_0
				a0 := key_p
				a1 := prm
				a2 := off_p
				invoke _aes_ocb3_init_offset

				// Process full 16-byte plaintext blocks
				m_blk = mem64[prm + AesAeadParams.len]
				m_blk >>= 4
				idx = 1
				while idx <=u m_blk do
					addr_stack @a0, frame.l0_b
					a1 := idx
					addr_stack @a2, frame.li_b
					invoke _aes_ocb3_l_ntz

					addr_stack @a2, frame.li_b
					t0 = mem64[off_p]
					t1 = mem64[a2]
					t0 ^= t1
					mem64[off_p] = t0
					t0 = mem64[off_p + 8]
					t1 = mem64[a2 + 8]
					t0 ^= t1
					mem64[off_p + 8] = t0

					// Copy P_i to tmp (in-place safe!)
					addr_stack @a0, frame.tmp
					a1 = idx
					a1 -= 1
					a1 <<= 4
					t0 = mem64[prm + AesAeadParams.src]
					a1 += t0
					t0 = mem64[a1]
					t1 = mem64[a1 + 8]
					mem64[a0] = t0
					mem64[a0 + 8] = t1

					// Checksum ^= P_i
					addr_stack @a1, frame.csum
					t0 = mem64[a1]
					t1 = mem64[a0]
					t0 ^= t1
					mem64[a1] = t0
					t0 = mem64[a1 + 8]
					t1 = mem64[a0 + 8]
					t0 ^= t1
					mem64[a1 + 8] = t0

					// C_i = Enc(k, P_i ^ Offset) ^ Offset
					t0 = mem64[a0]
					t1 = mem64[off_p]
					t0 ^= t1
					mem64[a0] = t0
					t0 = mem64[a0 + 8]
					t1 = mem64[off_p + 8]
					t0 ^= t1
					mem64[a0 + 8] = t0

					a0 := key_p
					addr_stack @a1, frame.tmp
					addr_stack @a2, frame.tmp
					invoke encrypt_block

					a0 = idx
					a0 -= 1
					a0 <<= 4
					t0 = mem64[prm + AesAeadParams.dst]
					a0 += t0
					addr_stack @a1, frame.tmp
					t0 = mem64[a1]
					t1 = mem64[off_p]
					t0 ^= t1
					mem64[a0] = t0
					t0 = mem64[a1 + 8]
					t1 = mem64[off_p + 8]
					t0 ^= t1
					mem64[a0 + 8] = t0

					idx += 1
				end

				// Partial final plaintext block
				t0 = mem64[prm + AesAeadParams.len]
				t0 &= 15
				if t0 >u 0 then
					a0 := off_p
					a1 := off_p
					addr_stack @a2, frame.lstar
					invoke _aes_xor16

					a0 := key_p
					a1 := off_p
					addr_stack @a2, frame.pad_b
					invoke encrypt_block

					// Copy P_* || 0x80 || 0... into tmp BEFORE writing dst (in-place safe!)
					addr_stack @a0, frame.tmp
					a1 = 16
					invoke ct.memzero

					addr_stack @a0, frame.tmp
					a1 = m_blk
					a1 <<= 4
					t0 = mem64[prm + AesAeadParams.src]
					a1 += t0
					a2 = mem64[prm + AesAeadParams.len]
					a2 &= 15
					invoke _aes_copy

					addr_stack @a0, frame.tmp
					a2 = mem64[prm + AesAeadParams.len]
					a2 &= 15
					t0 = 0x80
					mem8[a0 + a2] = t0

					// Checksum ^= P_*_padded
					addr_stack @a0, frame.csum
					addr_stack @a1, frame.csum
					addr_stack @a2, frame.tmp
					invoke _aes_xor16

					// C_* = P_* ^ Pad[0..rem-1]
					a0 = m_blk
					a0 <<= 4
					t0 = mem64[prm + AesAeadParams.dst]
					a0 += t0
					addr_stack @a1, frame.tmp
					addr_stack @a2, frame.pad_b
					a3 = mem64[prm + AesAeadParams.len]
					a3 &= 15
					while a3 >u 0 do
						t0 = mem8[a1]
						t1 = mem8[a2]
						t0 ^= t1
						mem8[a0] = t0
						a0 += 1
						a1 += 1
						a2 += 1
						a3 -= 1
					end
				end

				// Tag = Enc(k, Checksum ^ Offset ^ L_$) ^ HASH(k, A)
				addr_stack @a0, frame.tmp
				addr_stack @a1, frame.csum
				a2 := off_p
				invoke _aes_xor16

				addr_stack @a0, frame.tmp
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.ldol
				invoke _aes_xor16

				a0 := key_p
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.tmp
				invoke encrypt_block

				a0 := key_p
				a1 := prm
				addr_stack @a2, frame.lstar
				addr_stack @a3, frame.pad_b
				invoke _aes_ocb3_hash

				addr_stack @a0, frame.tmp
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.pad_b
				invoke _aes_xor16

				a0 = mem64[prm + AesAeadParams.tag]
				addr_stack @a1, frame.tmp
				a2 = mem64[prm + AesAeadParams.tag_len]
				invoke _aes_copy

				addr_stack @a0, frame.lstar
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.ldol
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.l0_b
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.li_b
				a1 = 16
				invoke ct.memzero
				a0 := off_p
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.csum
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.tmp
				a1 = 16
				invoke ct.memzero
				addr_stack @a0, frame.pad_b
				a1 = 16
				invoke ct.memzero
				rv = 1
			end
		end
		ret
	end

// ---- Public: ocb3_open(p: *const AesAeadParams): bool ----
align 4
ocb3_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prm @ abi.s0, key_p @ abi.s1, off_p @ abi.s2, idx @ abi.s3, m_blk @ abi.s4

		if a0 == 0 then
			rv = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lstar: u8[16], ldol: u8[16], l0_b: u8[16], li_b: u8[16], off_b: u8[16], csum: u8[16], tmp: u8[16], pad_b: u8[16]), align 16
			prm := a0
			key_p = mem64[prm + AesAeadParams.key]
			addr_stack @off_p, frame.off_b

			a0 := key_p
			invoke _aes_valid_key
			if rv == 1 then
				t0 = mem64[prm + AesAeadParams.nonce_len]
				t1 = mem64[prm + AesAeadParams.tag_len]
				a1 = mem64[prm + AesAeadParams.nonce]
				a2 = mem64[prm + AesAeadParams.tag]
				if a1 == 0 then
					rv = 0
				end
				if a2 == 0 then
					rv = 0
				end
				if t0 <u 1 then
					rv = 0
				end
				if t0 >u 15 then
					rv = 0
				end
				if t1 <u 1 then
					rv = 0
				end
				if t1 >u 16 then
					rv = 0
				end
				t0 = mem64[prm + AesAeadParams.len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.src]
					a2 = mem64[prm + AesAeadParams.dst]
					if a1 == 0 then
						rv = 0
					end
					if a2 == 0 then
						rv = 0
					end
				end
				t0 = mem64[prm + AesAeadParams.aad_len]
				if t0 >u 0 then
					a1 = mem64[prm + AesAeadParams.aad]
					if a1 == 0 then
						rv = 0
					end
				end
			end

			if rv == 1 then
				addr_stack @a0, frame.csum
				a1 = 16
				invoke ct.memzero

				a0 := key_p
				addr_stack @a1, frame.csum
				addr_stack @a2, frame.lstar
				invoke encrypt_block

				addr_stack @a0, frame.ldol
				addr_stack @a1, frame.lstar
				a2 = 16
				invoke _aes_copy
				addr_stack @a0, frame.ldol
				invoke _aes_dbl_be128

				addr_stack @a0, frame.l0_b
				addr_stack @a1, frame.ldol
				a2 = 16
				invoke _aes_copy
				addr_stack @a0, frame.l0_b
				invoke _aes_dbl_be128

				a0 := key_p
				a1 := prm
				a2 := off_p
				invoke _aes_ocb3_init_offset

				m_blk = mem64[prm + AesAeadParams.len]
				m_blk >>= 4
				idx = 1
				while idx <=u m_blk do
					addr_stack @a0, frame.l0_b
					a1 := idx
					addr_stack @a2, frame.li_b
					invoke _aes_ocb3_l_ntz

					addr_stack @a2, frame.li_b
					t0 = mem64[off_p]
					t1 = mem64[a2]
					t0 ^= t1
					mem64[off_p] = t0
					t0 = mem64[off_p + 8]
					t1 = mem64[a2 + 8]
					t0 ^= t1
					mem64[off_p + 8] = t0

					// P_i = Dec(k, C_i ^ Offset) ^ Offset
					addr_stack @a0, frame.tmp
					a1 = idx
					a1 -= 1
					a1 <<= 4
					t0 = mem64[prm + AesAeadParams.src]
					a1 += t0
					t0 = mem64[a1]
					t1 = mem64[off_p]
					t0 ^= t1
					mem64[a0] = t0
					t0 = mem64[a1 + 8]
					t1 = mem64[off_p + 8]
					t0 ^= t1
					mem64[a0 + 8] = t0

					a0 := key_p
					addr_stack @a1, frame.tmp
					addr_stack @a2, frame.tmp
					invoke decrypt_block

					addr_stack @a1, frame.tmp
					t0 = mem64[a1]
					t1 = mem64[off_p]
					t0 ^= t1
					mem64[a1] = t0
					t0 = mem64[a1 + 8]
					t1 = mem64[off_p + 8]
					t0 ^= t1
					mem64[a1 + 8] = t0

					a0 = idx
					a0 -= 1
					a0 <<= 4
					t0 = mem64[prm + AesAeadParams.dst]
					a0 += t0
					t0 = mem64[a1]
					t1 = mem64[a1 + 8]
					mem64[a0] = t0
					mem64[a0 + 8] = t1

					addr_stack @a0, frame.csum
					t0 = mem64[a0]
					t1 = mem64[a1]
					t0 ^= t1
					mem64[a0] = t0
					t0 = mem64[a0 + 8]
					t1 = mem64[a1 + 8]
					t0 ^= t1
					mem64[a0 + 8] = t0

					idx += 1
				end

				t0 = mem64[prm + AesAeadParams.len]
				t0 &= 15
				if t0 >u 0 then
					a0 := off_p
					a1 := off_p
					addr_stack @a2, frame.lstar
					invoke _aes_xor16

					a0 := key_p
					a1 := off_p
					addr_stack @a2, frame.pad_b
					invoke encrypt_block

					addr_stack @a0, frame.tmp
					a1 = 16
					invoke ct.memzero

					a0 = m_blk
					a0 <<= 4
					a1 = a0
					t0 = mem64[prm + AesAeadParams.dst]
					a0 += t0
					t0 = mem64[prm + AesAeadParams.src]
					a1 += t0
					addr_stack @a2, frame.pad_b
					a3 = mem64[prm + AesAeadParams.len]
					a3 &= 15
					while a3 >u 0 do
						t0 = mem8[a1]
						t1 = mem8[a2]
						t0 ^= t1
						mem8[a0] = t0
						a0 += 1
						a1 += 1
						a2 += 1
						a3 -= 1
					end

					// Copy decrypted P_* into tmp and append 0x80
					addr_stack @a0, frame.tmp
					a1 = m_blk
					a1 <<= 4
					t0 = mem64[prm + AesAeadParams.dst]
					a1 += t0
					a2 = mem64[prm + AesAeadParams.len]
					a2 &= 15
					invoke _aes_copy

					addr_stack @a0, frame.tmp
					a2 = mem64[prm + AesAeadParams.len]
					a2 &= 15
					t0 = 0x80
					mem8[a0 + a2] = t0

					addr_stack @a0, frame.csum
					addr_stack @a1, frame.csum
					addr_stack @a2, frame.tmp
					invoke _aes_xor16
				end

				addr_stack @a0, frame.tmp
				addr_stack @a1, frame.csum
				a2 := off_p
				invoke _aes_xor16

				addr_stack @a0, frame.tmp
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.ldol
				invoke _aes_xor16

				a0 := key_p
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.tmp
				invoke encrypt_block

				a0 := key_p
				a1 := prm
				addr_stack @a2, frame.lstar
				addr_stack @a3, frame.pad_b
				invoke _aes_ocb3_hash

				addr_stack @a0, frame.tmp
				addr_stack @a1, frame.tmp
				addr_stack @a2, frame.pad_b
				invoke _aes_xor16

				// Constant-time tag verification
				addr_stack @a0, frame.tmp
				a1 = mem64[prm + AesAeadParams.tag]
				a2 = mem64[prm + AesAeadParams.tag_len]
				invoke ct.eq

				if rv == 0 then
					a0 = mem64[prm + AesAeadParams.dst]
					a1 = mem64[prm + AesAeadParams.len]
					invoke ct.memzero
					addr_stack @a0, frame.lstar
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.ldol
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.l0_b
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.li_b
					a1 = 16
					invoke ct.memzero
					a0 := off_p
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.csum
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.tmp
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.pad_b
					a1 = 16
					invoke ct.memzero
					rv = 0
				else
					addr_stack @a0, frame.lstar
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.ldol
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.l0_b
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.li_b
					a1 = 16
					invoke ct.memzero
					a0 := off_p
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.csum
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.tmp
					a1 = 16
					invoke ct.memzero
					addr_stack @a0, frame.pad_b
					a1 = 16
					invoke ct.memzero
					rv = 1
				end
			end
		end
		ret
	end

end
