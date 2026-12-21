// std/net/tls13_record.asm — Layer 1: Dual-Arch RFC 8446 TLS 1.3 Key Schedule & Record Protection Layer
// Dependencies: Layer 1 only (std/crypto/sha256.asm, std/crypto/aes_gcm.asm, std/crypto/chacha20_poly1305.asm).
// Zero OS dependencies, zero syscalls, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. 100% pure portable `do ... end` (zero native arms).
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).
// Regions: rodata, text

module_version 1, 0, 0

import "std/crypto/sha256.asm" as sha
import "std/crypto/sha512.asm" as sha512
import "std/crypto/aes_gcm.asm" as aes
import "std/crypto/chacha20_poly1305.asm" as cc

// ============================================================================
// Constants (RFC 8446 §5 & §B.4)
// ============================================================================

// Cipher suites
TLS_AES_128_GCM_SHA256       = 0x1301
TLS_AES_256_GCM_SHA384       = 0x1302
TLS_CHACHA20_POLY1305_SHA256 = 0x1303

// Record content types
TLS_CT_CHANGE_CIPHER_SPEC    = 20
TLS_CT_ALERT                 = 21
TLS_CT_HANDSHAKE             = 22
TLS_CT_APPDATA               = 23

// Record sizing
TLS_RECORD_HDR_LEN           = 5
TLS_MAX_PLAINTEXT            = 16384
TLS_MAX_CIPHERTEXT           = 16640
TLS_TAG_LEN                  = 16

// ============================================================================
// Structs (C layout)
// ============================================================================

struct Tls13Traffic, layout=c
	cipher: u32                 // +0..3    0x1301, 0x1302, or 0x1303
	active: u32                 // +4..7    1 if initialized/active, 0 otherwise
	seq:    u64                 // +8..15   64-bit record sequence number
	secret: u8[48]              // +16..63  current traffic secret (32B for SHA-256, 48B for SHA-384)
	key:    u8[32]              // +64..95  derived AEAD key (16B for 0x1301, 32B for 0x1302/0x1303)
	iv:     u8[12]              // +96..107 derived 12-byte static IV
	_pad:   u32                 // +108..111 alignment padding
end
assert Tls13Traffic.SIZE == 112
assert Tls13Traffic.cipher == 0
assert Tls13Traffic.active == 4
assert Tls13Traffic.seq == 8
assert Tls13Traffic.secret == 16
assert Tls13Traffic.key == 64
assert Tls13Traffic.iv == 96
assert Tls13Traffic._pad == 108

struct Tls13KeySched, layout=c
	early_secret:  u8[48]       // +0..47
	hs_secret:     u8[48]       // +48..95
	master_secret: u8[48]       // +96..143
	c_hs_secret:   u8[48]       // +144..191
	s_hs_secret:   u8[48]       // +192..239
	c_ap_secret:   u8[48]       // +240..287
	s_ap_secret:   u8[48]       // +288..335
	cipher:        u32          // +336..339 selected cipher suite (default 0x1301)
	_pad:          u32          // +340..343
end
assert Tls13KeySched.SIZE == 344
assert Tls13KeySched.early_secret == 0
assert Tls13KeySched.hs_secret == 48
assert Tls13KeySched.master_secret == 96
assert Tls13KeySched.c_hs_secret == 144
assert Tls13KeySched.s_hs_secret == 192
assert Tls13KeySched.c_ap_secret == 240
assert Tls13KeySched.s_ap_secret == 288
assert Tls13KeySched.cipher == 336
assert Tls13KeySched._pad == 340

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function hkdf_expand_label(secret32: *const u8, label_cstr: *const u8, ctx: *const u8, ctx_len: usize, out: *u8, out_len: usize): bool
contract hkdf_expand_label
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1856
	stack_net 0
end

// hydro: function hkdf_expand_label_384(secret48: *const u8, label_cstr: *const u8, ctx: *const u8, ctx_len: usize, out: *u8, out_len: usize): bool
contract hkdf_expand_label_384
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2944
	stack_net 0
end

// hydro: function derive_secret(secret32: *const u8, label_cstr: *const u8, transcript_hash32: *const u8, out32: *u8): bool
contract derive_secret
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1856
	stack_net 0
end

// hydro: function derive_secret_384(secret48: *const u8, label_cstr: *const u8, transcript_hash48: *const u8, out48: *u8): bool
contract derive_secret_384
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2944
	stack_net 0
end

// hydro: function key_schedule_init(ks: *Tls13KeySched)
contract key_schedule_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 2304
	stack_net 0
end

// hydro: function key_schedule_init_cipher(ks: *Tls13KeySched, cipher: u32)
contract key_schedule_init_cipher
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 2304
	stack_net 0
end

// hydro: function derive_handshake(ks: *Tls13KeySched, shared_secret: *const u8, shared_len: usize, sh_transcript_hash: *const u8): bool
contract derive_handshake
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3200
	stack_net 0
end

// hydro: function derive_master(ks: *Tls13KeySched, sf_transcript_hash: *const u8): bool
contract derive_master
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3200
	stack_net 0
end

// hydro: function finished_verify_data(base_secret32: *const u8, transcript_hash32: *const u8, out32: *u8): bool
contract finished_verify_data
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3200
	stack_net 0
end

// hydro: function finished_verify_data_cipher(cipher: u32, base_secret: *const u8, transcript_hash: *const u8, out: *u8): bool
contract finished_verify_data_cipher
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3200
	stack_net 0
end

// hydro: function traffic_init(tr: *Tls13Traffic, cipher: u32, secret: *const u8): bool
contract traffic_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3200
	stack_net 0
end

// hydro: function traffic_update_key(tr: *Tls13Traffic): bool
contract traffic_update_key
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 3456
	stack_net 0
end

contract tls13_hmac_384
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 2048
	stack_net 0
end

contract tls13_hkdf_expand_384
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2560
	stack_net 0
end

// prove: secret_mem abi.arg0
// prove: secret abi.arg1
contract tls13_build_nonce
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, 12)
	requires  no_uadd_ovf(abi.arg2, 12)
	reads     abi.arg0, 12
	writes    abi.arg2, 12
	disjoint  abi.arg0, 12, abi.arg2, 12
	ensures   mem32[old(abi.arg2)] == old(mem32[abi.arg0])
	ensures   mem64[old(abi.arg2)] == (old(mem64[abi.arg0]) ^ (((old(abi.arg1) & 0xff) << 56) | (((old(abi.arg1) >> 8) & 0xff) << 48) | (((old(abi.arg1) >> 16) & 0xff) << 40) | (((old(abi.arg1) >> 24) & 0xff) << 32) | (((old(abi.arg1) >> 32) & 0xff) << 24) | (((old(abi.arg1) >> 40) & 0xff) << 16) | (((old(abi.arg1) >> 48) & 0xff) << 8) | ((old(abi.arg1) >> 56) & 0xff)) << 32)
	ensures   mem32[old(abi.arg2) + 8] == (old(mem32[abi.arg0 + 8]) ^ (((old(abi.arg1) & 0xff) << 24) | (((old(abi.arg1) >> 8) & 0xff) << 16) | (((old(abi.arg1) >> 16) & 0xff) << 8) | ((old(abi.arg1) >> 24) & 0xff)))
	ensures   mem64[old(abi.arg2) + 4] == (old(mem64[abi.arg0 + 4]) ^ (((old(abi.arg1) & 0xff) << 56) | (((old(abi.arg1) >> 8) & 0xff) << 48) | (((old(abi.arg1) >> 16) & 0xff) << 40) | (((old(abi.arg1) >> 24) & 0xff) << 32) | (((old(abi.arg1) >> 32) & 0xff) << 24) | (((old(abi.arg1) >> 40) & 0xff) << 16) | (((old(abi.arg1) >> 48) & 0xff) << 8) | ((old(abi.arg1) >> 56) & 0xff)))
end

// hydro: function seal(tr: *Tls13Traffic, inner_type: u32, pt: *const u8, pt_len: usize, rec_out: *u8, rec_cap: usize): (usize, bool)
contract seal
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// hydro: function open(tr: *Tls13Traffic, rec: *const u8, rec_len: usize, pt_out: *u8, pt_cap: usize, inner_type_out: *u8): (usize, bool)
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// ============================================================================
// Read-Only Constants Region
// ============================================================================
region rodata, align=16

tls13_zeros48:
tls13_zeros32:
	fill 48, 0
	assert $ - tls13_zeros48 == 48

	// SHA-256("") = e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
tls13_empty_sha256:
	byte 0xe3, 0xb0, 0xc4, 0x42, 0x98, 0xfc, 0x1c, 0x14
	byte 0x9a, 0xfb, 0xf4, 0xc8, 0x99, 0x6f, 0xb9, 0x24
	byte 0x27, 0xae, 0x41, 0xe4, 0x64, 0x9b, 0x93, 0x4c
	byte 0xa4, 0x95, 0x99, 0x1b, 0x78, 0x52, 0xb8, 0x55
	assert $ - tls13_empty_sha256 == 32

	// SHA-384("") = 38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b
tls13_empty_sha384:
	byte 0x38, 0xb0, 0x60, 0xa7, 0x51, 0xac, 0x96, 0x38
	byte 0x4c, 0xd9, 0x32, 0x7e, 0xb1, 0xb1, 0xe3, 0x6a
	byte 0x21, 0xfd, 0xb7, 0x11, 0x14, 0xbe, 0x07, 0x43
	byte 0x4c, 0x0c, 0xc7, 0xbf, 0x63, 0xf6, 0xe1, 0xda
	byte 0x27, 0x4e, 0xde, 0xbf, 0xe7, 0x6f, 0x65, 0xfb
	byte 0xd5, 0x1a, 0xd2, 0xf1, 0x48, 0x98, 0xb9, 0x5b
	assert $ - tls13_empty_sha384 == 48

tls13_lbl_derived:
	byte "derived", 0

tls13_lbl_c_hs:
	byte "c hs traffic", 0

tls13_lbl_s_hs:
	byte "s hs traffic", 0

tls13_lbl_c_ap:
	byte "c ap traffic", 0

tls13_lbl_s_ap:
	byte "s ap traffic", 0

tls13_lbl_finished:
	byte "finished", 0

tls13_lbl_key:
	byte "key", 0

tls13_lbl_iv:
	byte "iv", 0

tls13_lbl_upd:
	byte "traffic upd", 0

end

// ============================================================================
// Implementation
// ============================================================================
region text, align=16

// ---- Internal: tls13_hmac_384(key, key_len, msg, msg_len, out48) ----
align 4
tls13_hmac_384:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let key_s @ abi.s0, klen_s @ abi.s1, msg_s @ abi.s2, mlen_s @ abi.s3, out_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kpad: u8[128], inner: u8[48], hctx: sha512.Sha512Ctx), align 16
			key_s = a0
			klen_s = a1
			msg_s = a2
			mlen_s = a3
			out_s = a4

			// Zero kpad[0..127]
			addr_stack @a0, frame.kpad
			t0 = 0
			t1 = 0
			while t1 <u 128 do
				mem64[a0 + t1] = t0
				t1 += 8
			end

			if klen_s >u 128 then
				a0 = key_s
				a1 = klen_s
				addr_stack @a2, frame.kpad
				invoke sha512.hash_384
			else
				addr_stack @a0, frame.kpad
				t1 = 0
				while t1 <u klen_s do
					t0 = mem8[key_s + t1]
					mem8[a0 + t1] = t0
					t1 += 1
				end
			end

			// kpad ^= 0x36
			addr_stack @a0, frame.kpad
			a1 = 0x36
			t1 = 0
			while t1 <u 128 do
				t0 = mem8[a0 + t1]
				t0 ~= a1
				mem8[a0 + t1] = t0
				t1 += 1
			end

			// inner = SHA-384(kpad || msg)
			addr_stack @a0, frame.hctx
			invoke sha512.init_384
			addr_stack @a0, frame.hctx
			addr_stack @a1, frame.kpad
			a2 = 128
			invoke sha512.update_384
			if mlen_s ~= 0 then
				addr_stack @a0, frame.hctx
				a1 = msg_s
				a2 = mlen_s
				invoke sha512.update_384
			end
			addr_stack @a0, frame.hctx
			addr_stack @a1, frame.inner
			invoke sha512.finish_384

			// kpad ^= 0x6A (0x36 ^ 0x5C)
			addr_stack @a0, frame.kpad
			a1 = 0x6A
			t1 = 0
			while t1 <u 128 do
				t0 = mem8[a0 + t1]
				t0 ~= a1
				mem8[a0 + t1] = t0
				t1 += 1
			end

			// out48 = SHA-384(kpad || inner)
			addr_stack @a0, frame.hctx
			invoke sha512.init_384
			addr_stack @a0, frame.hctx
			addr_stack @a1, frame.kpad
			a2 = 128
			invoke sha512.update_384
			addr_stack @a0, frame.hctx
			addr_stack @a1, frame.inner
			a2 = 48
			invoke sha512.update_384
			addr_stack @a0, frame.hctx
			a1 = out_s
			invoke sha512.finish_384

			// Scrub kpad (128B) and inner (48B)
			t0 = 0
			addr_stack @a0, frame.kpad
			t1 = 0
			while t1 <u 128 do
				mem64[a0 + t1] = t0
				t1 += 8
			end
			addr_stack @a0, frame.inner
			t1 = 0
			while t1 <u 48 do
				mem64[a0 + t1] = t0
				t1 += 8
			end
		end
		ret
	end

// ---- Internal: tls13_hkdf_expand_384(prk48, info, info_len, okm_out, okm_len) -> bool ----
// Supports info_len <= 256 and okm_len <= 255 * 48.
align 4
tls13_hkdf_expand_384:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prk_s @ abi.s0, info_s @ abi.s1, ilen_s @ abi.s2, out_s @ abi.s3, olen_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(t_blk: u8[48], msg_buf: u8[320], off: u64, ctr: u64, ok: u64), align 16
			prk_s = a0
			info_s = a1
			ilen_s = a2
			out_s = a3
			olen_s = a4
			t0 = 0
			mem64[stack + frame.ok] = t0

			t0 = 12240                  // 255 * 48
			if ilen_s <=u 256 then
				if olen_s <=u t0 then
					t0 = 0
					mem64[stack + frame.off] = t0
					t0 = 1
					mem64[stack + frame.ctr] = t0
					mem64[stack + frame.ok] = t0

					while t0 ~= 0 do
						a0 = mem64[stack + frame.off]
						if a0 >=u olen_s then
							break
						end
						a1 = mem64[stack + frame.ctr]
						addr_stack @a2, frame.msg_buf
						a3 = 0
						if a1 >u 1 then
							addr_stack @a4, frame.t_blk
							while a3 <u 48 do
								t0 = mem8[a4 + a3]
								mem8[a2 + a3] = t0
								a3 += 1
							end
						end
						t1 = 0
						while t1 <u ilen_s do
							t0 = mem8[info_s + t1]
							mem8[a2 + a3] = t0
							a3 += 1
							t1 += 1
						end
						mem8[a2 + a3] = a1
						a3 += 1

						// t_blk = HMAC-SHA384(prk_s, 48, msg_buf, a3)
						a0 = prk_s
						a1 = 48
						addr_stack @a4, frame.t_blk
						invoke tls13_hmac_384

						// Copy min(48, olen_s - off) bytes -> out_s + off
						a0 = mem64[stack + frame.off]
						a1 = olen_s
						a1 -= a0
						if a1 >u 48 then
							a1 = 48
						end
						addr_stack @a2, frame.t_blk
						t1 = 0
						while t1 <u a1 do
							t0 = mem8[a2 + t1]
							a3 = a0
							a3 += t1
							mem8[out_s + a3] = t0
							t1 += 1
						end
						a0 += a1
						mem64[stack + frame.off] = a0
						a1 = mem64[stack + frame.ctr]
						a1 += 1
						mem64[stack + frame.ctr] = a1
						t0 = 1
					end

					// Scrub t_blk (48B) and msg_buf (320B)
					t0 = 0
					addr_stack @a0, frame.t_blk
					t1 = 0
					while t1 <u 48 do
						mem64[a0 + t1] = t0
						t1 += 8
					end
					addr_stack @a0, frame.msg_buf
					t1 = 0
					while t1 <u 320 do
						mem64[a0 + t1] = t0
						t1 += 8
					end
				end
			end

			rv = mem64[stack + frame.ok]
		end
		ret
	end

// ---- RFC 8446 §7.1: hkdf_expand_label(secret32, label_cstr, ctx, ctx_len, out, out_len) -> bool ----
// Builds HkdfLabel = be16(out_len) || u8(6 + strlen(label)) || "tls13 " || label || u8(ctx_len) || ctx
// and invokes sha.hkdf_expand.
align 4
hkdf_expand_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sec_s @ abi.s0, lbl_s @ abi.s1, ctx_s @ abi.s2
		let ctx_len_s @ abi.s3, out_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(info: u8[256], exp_p: sha.HkdfExpandParams, out_len: u64), align 16
			sec_s = a0
			lbl_s = a1
			ctx_s = a2
			ctx_len_s = a3
			out_s = a4
			mem64[stack + frame.out_len] = a5

			// Validate out_len <= 65535 and ctx_len <= 255
			t0 = 65535
			if a5 >u t0 then
				rv = 0
			else
				if ctx_len_s >u 255 then
					rv = 0
				else
					// Compute label_len = strlen(lbl_s), bounded at 246 (since 10 + label_len + ctx_len <= 256)
					a0 = 0
					a1 = 1
					while a1 ~= 0 do
						t0 = mem8[lbl_s + a0]
						if t0 == 0 then
							a1 = 0
						else
							a0 += 1
							if a0 >u 246 then
								a1 = 0
							end
						end
					end

					// Check total HkdfLabel length: 10 + label_len + ctx_len <= 256
					a2 = a0
					a2 += ctx_len_s
					a2 += 10
					if a0 >u 246 then
						rv = 0
					else
						if a2 >u 256 then
							rv = 0
						else
							addr_stack @a3, frame.info

							// be16(out_len)
							t1 = mem64[stack + frame.out_len]
							t0 = t1
							t0 >>= 8
							mem8[a3 + 0] = t0
							mem8[a3 + 1] = t1

							// u8(6 + label_len)
							t0 = a0
							t0 += 6
							mem8[a3 + 2] = t0

							// "tls13 "
							t0 = 0x74
							mem8[a3 + 3] = t0
							t0 = 0x6c
							mem8[a3 + 4] = t0
							t0 = 0x73
							mem8[a3 + 5] = t0
							t0 = 0x31
							mem8[a3 + 6] = t0
							t0 = 0x33
							mem8[a3 + 7] = t0
							t0 = 0x20
							mem8[a3 + 8] = t0

							// label bytes
							a4 = 0
							while a4 <u a0 do
								t0 = mem8[lbl_s + a4]
								t1 = a4
								t1 += 9
								mem8[a3 + t1] = t0
								a4 += 1
							end

							// u8(ctx_len)
							a5 = a0
							a5 += 9
							mem8[a3 + a5] = ctx_len_s
							a5 += 1

							// ctx bytes
							a4 = 0
							while a4 <u ctx_len_s do
								t0 = mem8[ctx_s + a4]
								t1 = a5
								t1 += a4
								mem8[a3 + t1] = t0
								a4 += 1
							end

							// Call sha.hkdf_expand(&exp_p)
							addr_stack @a0, frame.exp_p
							mem64[a0 + sha.HkdfExpandParams.prk] = sec_s
							mem64[a0 + sha.HkdfExpandParams.info] = a3
							mem64[a0 + sha.HkdfExpandParams.info_len] = a2
							mem64[a0 + sha.HkdfExpandParams.okm_out] = out_s
							t0 = mem64[stack + frame.out_len]
							mem64[a0 + sha.HkdfExpandParams.okm_len] = t0
							invoke sha.hkdf_expand
						end
					end
				end
			end
		end
		ret
	end

// ---- RFC 8446 §7.1: hkdf_expand_label_384(secret48, label_cstr, ctx, ctx_len, out, out_len) -> bool ----
align 4
hkdf_expand_label_384:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sec_s @ abi.s0, lbl_s @ abi.s1, ctx_s @ abi.s2
		let ctx_len_s @ abi.s3, out_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(info: u8[256], out_len: u64), align 16
			sec_s = a0
			lbl_s = a1
			ctx_s = a2
			ctx_len_s = a3
			out_s = a4
			mem64[stack + frame.out_len] = a5

			t0 = 65535
			if a5 >u t0 then
				rv = 0
			else
				if ctx_len_s >u 255 then
					rv = 0
				else
					a0 = 0
					a1 = 1
					while a1 ~= 0 do
						t0 = mem8[lbl_s + a0]
						if t0 == 0 then
							a1 = 0
						else
							a0 += 1
							if a0 >u 246 then
								a1 = 0
							end
						end
					end

					a2 = a0
					a2 += ctx_len_s
					a2 += 10
					if a0 >u 246 then
						rv = 0
					else
						if a2 >u 256 then
							rv = 0
						else
							addr_stack @a3, frame.info

							t1 = mem64[stack + frame.out_len]
							t0 = t1
							t0 >>= 8
							mem8[a3 + 0] = t0
							mem8[a3 + 1] = t1

							t0 = a0
							t0 += 6
							mem8[a3 + 2] = t0

							t0 = 0x74
							mem8[a3 + 3] = t0
							t0 = 0x6c
							mem8[a3 + 4] = t0
							t0 = 0x73
							mem8[a3 + 5] = t0
							t0 = 0x31
							mem8[a3 + 6] = t0
							t0 = 0x33
							mem8[a3 + 7] = t0
							t0 = 0x20
							mem8[a3 + 8] = t0

							a4 = 0
							while a4 <u a0 do
								t0 = mem8[lbl_s + a4]
								t1 = a4
								t1 += 9
								mem8[a3 + t1] = t0
								a4 += 1
							end

							a5 = a0
							a5 += 9
							mem8[a3 + a5] = ctx_len_s
							a5 += 1

							a4 = 0
							while a4 <u ctx_len_s do
								t0 = mem8[ctx_s + a4]
								t1 = a5
								t1 += a4
								mem8[a3 + t1] = t0
								a4 += 1
							end

							a0 = sec_s
							a1 = a3
							// a2 already holds info_len
							a3 = out_s
							a4 = mem64[stack + frame.out_len]
							invoke tls13_hkdf_expand_384
						end
					end
				end
			end
		end
		ret
	end

// ---- RFC 8446 §7.1: derive_secret(secret32, label_cstr, transcript_hash32, out32) -> bool ----
align 4
derive_secret:
	do
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		a4 = a3
		a3 = 32
		a5 = 32
		tail_invoke hkdf_expand_label
	end

// ---- RFC 8446 §7.1: derive_secret_384(secret48, label_cstr, transcript_hash48, out48) -> bool ----
align 4
derive_secret_384:
	do
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		a4 = a3
		a3 = 48
		a5 = 48
		tail_invoke hkdf_expand_label_384
	end

// ---- RFC 8446 §7.1: key_schedule_init_cipher(ks: *Tls13KeySched, cipher: u32) ----
align 4
key_schedule_init_cipher:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let ks_s @ abi.s0, cip_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ext_p: sha.HkdfExtractParams), align 16
			ks_s = a0
			cip_s:32 = a1:32

			// Zero entire Tls13KeySched (344 bytes = 43 qwords)
			t0 = 0
			t1 = 0
			while t1 <u Tls13KeySched.SIZE do
				mem64[ks_s + t1] = t0
				t1 += 8
			end
			mem32[ks_s + Tls13KeySched.cipher] = cip_s:32

			t0 = TLS_AES_256_GCM_SHA384
			if cip_s == t0 then
				// early_secret = HKDF-Extract-SHA384(0^48, 0^48)
				addr @a0, tls13_zeros48
				a1 = 48
				addr @a2, tls13_zeros48
				a3 = 48
				a4 = ks_s
				invoke tls13_hmac_384
			else
				// early_secret = HKDF-Extract-SHA256(0^32, 0^32)
				addr_stack @a0, frame.ext_p
				addr @t0, tls13_zeros32
				mem64[a0 + sha.HkdfExtractParams.salt] = t0
				t1 = 32
				mem64[a0 + sha.HkdfExtractParams.salt_len] = t1
				mem64[a0 + sha.HkdfExtractParams.ikm] = t0
				mem64[a0 + sha.HkdfExtractParams.ikm_len] = t1
				mem64[a0 + sha.HkdfExtractParams.prk_out] = ks_s
				invoke sha.hkdf_extract
			end
		end
		ret
	end

// ---- RFC 8446 §7.1: key_schedule_init(ks: *Tls13KeySched) ----
// Zeroes ks and sets early_secret = HKDF-Extract(0^32, 0^32) for SHA-256 ciphers.
align 4
key_schedule_init:
	do
		let a1 @ abi.arg1
		a1 = TLS_AES_128_GCM_SHA256
		tail_invoke key_schedule_init_cipher
	end

// ---- RFC 8446 §7.1: derive_handshake(ks, shared_secret, shared_len, sh_transcript_hash) -> bool ----
align 4
derive_handshake:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ks_s @ abi.s0, ss_s @ abi.s1, ss_len_s @ abi.s2, sh_s @ abi.s3, ok_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(derived: u8[48], ext_p: sha.HkdfExtractParams), align 16
			ks_s = a0
			ss_s = a1
			ss_len_s = a2
			sh_s = a3
			ok_s = 0

			t0 = mem32[ks_s + Tls13KeySched.cipher]
			t1 = TLS_AES_256_GCM_SHA384
			if t0 == t1 then
				// SHA-384 key schedule
				a0 = ks_s
				addr @a1, tls13_lbl_derived
				addr @a2, tls13_empty_sha384
				addr_stack @a3, frame.derived
				invoke derive_secret_384

				if rv ~= 0 then
					addr_stack @a0, frame.derived
					a1 = 48
					a2 = ss_s
					a3 = ss_len_s
					a4 = ks_s
					a4 += Tls13KeySched.hs_secret
					invoke tls13_hmac_384

					a0 = ks_s
					a0 += Tls13KeySched.hs_secret
					addr @a1, tls13_lbl_c_hs
					a2 = sh_s
					a3 = ks_s
					a3 += Tls13KeySched.c_hs_secret
					invoke derive_secret_384

					if rv ~= 0 then
						a0 = ks_s
						a0 += Tls13KeySched.hs_secret
						addr @a1, tls13_lbl_s_hs
						a2 = sh_s
						a3 = ks_s
						a3 += Tls13KeySched.s_hs_secret
						invoke derive_secret_384
						ok_s = rv
					end
				end
			else
				// SHA-256 key schedule
				a0 = ks_s
				addr @a1, tls13_lbl_derived
				addr @a2, tls13_empty_sha256
				addr_stack @a3, frame.derived
				invoke derive_secret

				if rv ~= 0 then
					addr_stack @a0, frame.ext_p
					addr_stack @t0, frame.derived
					mem64[a0 + sha.HkdfExtractParams.salt] = t0
					t0 = 32
					mem64[a0 + sha.HkdfExtractParams.salt_len] = t0
					mem64[a0 + sha.HkdfExtractParams.ikm] = ss_s
					mem64[a0 + sha.HkdfExtractParams.ikm_len] = ss_len_s
					t0 = ks_s
					t0 += Tls13KeySched.hs_secret
					mem64[a0 + sha.HkdfExtractParams.prk_out] = t0
					invoke sha.hkdf_extract

					a0 = ks_s
					a0 += Tls13KeySched.hs_secret
					addr @a1, tls13_lbl_c_hs
					a2 = sh_s
					a3 = ks_s
					a3 += Tls13KeySched.c_hs_secret
					invoke derive_secret

					if rv ~= 0 then
						a0 = ks_s
						a0 += Tls13KeySched.hs_secret
						addr @a1, tls13_lbl_s_hs
						a2 = sh_s
						a3 = ks_s
						a3 += Tls13KeySched.s_hs_secret
						invoke derive_secret
						ok_s = rv
					end
				end
			end

			// Scrub derived secret (48B)
			t0 = 0
			mem64[stack + frame.derived + 0] = t0
			mem64[stack + frame.derived + 8] = t0
			mem64[stack + frame.derived + 16] = t0
			mem64[stack + frame.derived + 24] = t0
			mem64[stack + frame.derived + 32] = t0
			mem64[stack + frame.derived + 40] = t0

			rv = ok_s
		end
		ret
	end

// ---- RFC 8446 §7.1: derive_master(ks, sf_transcript_hash) -> bool ----
align 4
derive_master:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ks_s @ abi.s0, sf_s @ abi.s1, ok_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(derived: u8[48], ext_p: sha.HkdfExtractParams), align 16
			ks_s = a0
			sf_s = a1
			ok_s = 0

			t0 = mem32[ks_s + Tls13KeySched.cipher]
			t1 = TLS_AES_256_GCM_SHA384
			if t0 == t1 then
				// SHA-384 key schedule
				a0 = ks_s
				a0 += Tls13KeySched.hs_secret
				addr @a1, tls13_lbl_derived
				addr @a2, tls13_empty_sha384
				addr_stack @a3, frame.derived
				invoke derive_secret_384

				if rv ~= 0 then
					addr_stack @a0, frame.derived
					a1 = 48
					addr @a2, tls13_zeros48
					a3 = 48
					a4 = ks_s
					a4 += Tls13KeySched.master_secret
					invoke tls13_hmac_384

					a0 = ks_s
					a0 += Tls13KeySched.master_secret
					addr @a1, tls13_lbl_c_ap
					a2 = sf_s
					a3 = ks_s
					a3 += Tls13KeySched.c_ap_secret
					invoke derive_secret_384

					if rv ~= 0 then
						a0 = ks_s
						a0 += Tls13KeySched.master_secret
						addr @a1, tls13_lbl_s_ap
						a2 = sf_s
						a3 = ks_s
						a3 += Tls13KeySched.s_ap_secret
						invoke derive_secret_384
						ok_s = rv
					end
				end
			else
				// SHA-256 key schedule
				a0 = ks_s
				a0 += Tls13KeySched.hs_secret
				addr @a1, tls13_lbl_derived
				addr @a2, tls13_empty_sha256
				addr_stack @a3, frame.derived
				invoke derive_secret

				if rv ~= 0 then
					addr_stack @a0, frame.ext_p
					addr_stack @t0, frame.derived
					mem64[a0 + sha.HkdfExtractParams.salt] = t0
					t0 = 32
					mem64[a0 + sha.HkdfExtractParams.salt_len] = t0
					addr @t0, tls13_zeros32
					mem64[a0 + sha.HkdfExtractParams.ikm] = t0
					t0 = 32
					mem64[a0 + sha.HkdfExtractParams.ikm_len] = t0
					t0 = ks_s
					t0 += Tls13KeySched.master_secret
					mem64[a0 + sha.HkdfExtractParams.prk_out] = t0
					invoke sha.hkdf_extract

					a0 = ks_s
					a0 += Tls13KeySched.master_secret
					addr @a1, tls13_lbl_c_ap
					a2 = sf_s
					a3 = ks_s
					a3 += Tls13KeySched.c_ap_secret
					invoke derive_secret

					if rv ~= 0 then
						a0 = ks_s
						a0 += Tls13KeySched.master_secret
						addr @a1, tls13_lbl_s_ap
						a2 = sf_s
						a3 = ks_s
						a3 += Tls13KeySched.s_ap_secret
						invoke derive_secret
						ok_s = rv
					end
				end
			end

			// Scrub derived secret (48B)
			t0 = 0
			mem64[stack + frame.derived + 0] = t0
			mem64[stack + frame.derived + 8] = t0
			mem64[stack + frame.derived + 16] = t0
			mem64[stack + frame.derived + 24] = t0
			mem64[stack + frame.derived + 32] = t0
			mem64[stack + frame.derived + 40] = t0

			rv = ok_s
		end
		ret
	end

// ---- RFC 8446 §4.4.4: finished_verify_data_cipher(cipher, base_secret, transcript_hash, out) -> bool ----
align 4
finished_verify_data_cipher:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cip_s @ abi.s0, hash_s @ abi.s1, out_s @ abi.s2, ok_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fin_key: u8[48], hm_p: sha.HmacParams), align 16
			cip_s:32 = a0:32
			hash_s = a2
			out_s = a3
			ok_s = 0

			t0 = TLS_AES_256_GCM_SHA384
			if cip_s == t0 then
				a0 = a1
				addr @a1, tls13_lbl_finished
				a2 = 0
				a3 = 0
				addr_stack @a4, frame.fin_key
				a5 = 48
				invoke hkdf_expand_label_384

				if rv ~= 0 then
					addr_stack @a0, frame.fin_key
					a1 = 48
					a2 = hash_s
					a3 = 48
					a4 = out_s
					invoke tls13_hmac_384
					ok_s = 1
				end
			else
				a0 = a1
				addr @a1, tls13_lbl_finished
				a2 = 0
				a3 = 0
				addr_stack @a4, frame.fin_key
				a5 = 32
				invoke hkdf_expand_label

				if rv ~= 0 then
					addr_stack @a0, frame.hm_p
					addr_stack @t0, frame.fin_key
					mem64[a0 + sha.HmacParams.key] = t0
					t0 = 32
					mem64[a0 + sha.HmacParams.key_len] = t0
					mem64[a0 + sha.HmacParams.msg] = hash_s
					mem64[a0 + sha.HmacParams.msg_len] = t0
					mem64[a0 + sha.HmacParams.out] = out_s
					invoke sha.hmac
					ok_s = 1
				end
			end

			// Scrub finished_key (48B)
			t0 = 0
			mem64[stack + frame.fin_key + 0] = t0
			mem64[stack + frame.fin_key + 8] = t0
			mem64[stack + frame.fin_key + 16] = t0
			mem64[stack + frame.fin_key + 24] = t0
			mem64[stack + frame.fin_key + 32] = t0
			mem64[stack + frame.fin_key + 40] = t0

			rv = ok_s
		end
		ret
	end

// ---- RFC 8446 §4.4.4: finished_verify_data(base_secret32, transcript_hash32, out32) -> bool ----
align 4
finished_verify_data:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a3 = a2
		a2 = a1
		a1 = a0
		a0 = TLS_AES_128_GCM_SHA256
		tail_invoke finished_verify_data_cipher
	end

// ---- RFC 8446 §7.3: traffic_init(tr: *Tls13Traffic, cipher: u32, secret: *const u8) -> bool ----
align 4
traffic_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let tr_s @ abi.s0, cipher_s @ abi.s1, klen_s @ abi.s2, is384_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			tr_s = a0
			cipher_s:32 = a1:32

			klen_s = 0
			is384_s = 0
			t0 = TLS_AES_128_GCM_SHA256
			if cipher_s == t0 then
				klen_s = 16
			else
				t0 = TLS_AES_256_GCM_SHA384
				if cipher_s == t0 then
					klen_s = 32
					is384_s = 1
				else
					t0 = TLS_CHACHA20_POLY1305_SHA256
					if cipher_s == t0 then
						klen_s = 32
					end
				end
			end

			if klen_s == 0 then
				rv = 0
			else
				// Copy secret (32B or 48B) -> tr.secret
				t0 = mem64[a2 + 0]
				mem64[tr_s + Tls13Traffic.secret + 0] = t0
				t0 = mem64[a2 + 8]
				mem64[tr_s + Tls13Traffic.secret + 8] = t0
				t0 = mem64[a2 + 16]
				mem64[tr_s + Tls13Traffic.secret + 16] = t0
				t0 = mem64[a2 + 24]
				mem64[tr_s + Tls13Traffic.secret + 24] = t0
				if is384_s ~= 0 then
					t0 = mem64[a2 + 32]
					mem64[tr_s + Tls13Traffic.secret + 32] = t0
					t0 = mem64[a2 + 40]
					mem64[tr_s + Tls13Traffic.secret + 40] = t0
				else
					t0 = 0
					mem64[tr_s + Tls13Traffic.secret + 32] = t0
					mem64[tr_s + Tls13Traffic.secret + 40] = t0
				end

				// Zero tr.key[0..31]
				t0 = 0
				mem64[tr_s + Tls13Traffic.key + 0] = t0
				mem64[tr_s + Tls13Traffic.key + 8] = t0
				mem64[tr_s + Tls13Traffic.key + 16] = t0
				mem64[tr_s + Tls13Traffic.key + 24] = t0

				// Derive key = HKDF-Expand-Label(secret, "key", "", klen)
				a0 = tr_s
				a0 += Tls13Traffic.secret
				addr @a1, tls13_lbl_key
				a2 = 0
				a3 = 0
				a4 = tr_s
				a4 += Tls13Traffic.key
				a5 = klen_s
				if is384_s ~= 0 then
					invoke hkdf_expand_label_384
				else
					invoke hkdf_expand_label
				end

				if rv ~= 0 then
					// Derive iv = HKDF-Expand-Label(secret, "iv", "", 12)
					a0 = tr_s
					a0 += Tls13Traffic.secret
					addr @a1, tls13_lbl_iv
					a2 = 0
					a3 = 0
					a4 = tr_s
					a4 += Tls13Traffic.iv
					a5 = 12
					if is384_s ~= 0 then
						invoke hkdf_expand_label_384
					else
						invoke hkdf_expand_label
					end

					if rv ~= 0 then
						mem32[tr_s + Tls13Traffic.cipher] = cipher_s:32
						t0 = 1
						mem32[tr_s + Tls13Traffic.active] = t0:32
						t0 = 0
						mem64[tr_s + Tls13Traffic.seq] = t0
						mem32[tr_s + Tls13Traffic._pad] = t0:32
						rv = 1
					end
				end
			end
		end
		ret
	end

// ---- RFC 8446 §7.2: traffic_update_key(tr: *Tls13Traffic) -> bool ----
// Atomic: derives next secret/key/iv into stack temporaries first so failure leaves `tr` intact.
align 4
traffic_update_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let tr_s @ abi.s0, ok_s @ abi.s1, is384_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(next_sec: u8[48], next_tr: Tls13Traffic), align 16
			tr_s = a0
			ok_s = 0

			t0 = mem32[tr_s + Tls13Traffic.active]
			if t0 ~= 0 then
				t0 = mem32[tr_s + Tls13Traffic.cipher]
				t1 = TLS_AES_256_GCM_SHA384
				is384_s = 0
				if t0 == t1 then
					is384_s = 1
				end

				// next_sec = HKDF-Expand-Label(tr.secret, "traffic upd", "", 32 or 48)
				a0 = tr_s
				a0 += Tls13Traffic.secret
				addr @a1, tls13_lbl_upd
				a2 = 0
				a3 = 0
				addr_stack @a4, frame.next_sec
				if is384_s ~= 0 then
					a5 = 48
					invoke hkdf_expand_label_384
				else
					a5 = 32
					invoke hkdf_expand_label
				end

				if rv ~= 0 then
					// Derive into temporary Tls13Traffic first (atomic)
					addr_stack @a0, frame.next_tr
					a1 = mem32[tr_s + Tls13Traffic.cipher]
					addr_stack @a2, frame.next_sec
					invoke traffic_init
					if rv ~= 0 then
						// Commit next_tr -> tr_s (112 bytes = 14 qwords)
						addr_stack @a0, frame.next_tr
						t1 = 0
						while t1 <u Tls13Traffic.SIZE do
							t0 = mem64[a0 + t1]
							mem64[tr_s + t1] = t0
							t1 += 8
						end
						ok_s = 1
					end
				end

				// Scrub next_sec (48B) and next_tr (112B)
				t0 = 0
				t1 = 0
				addr_stack @a0, frame.next_sec
				while t1 <u 48 do
					mem64[a0 + t1] = t0
					t1 += 8
				end
				t1 = 0
				addr_stack @a0, frame.next_tr
				while t1 <u Tls13Traffic.SIZE do
					mem64[a0 + t1] = t0
					t1 += 8
				end
			end

			rv = ok_s
		end
		ret
	end

// ---- Internal: tls13_build_nonce(iv12: *const u8, seq: u64, out12: *u8) ----
// RFC 8446 §5.3: nonce = iv XOR (0x00000000 || be64(seq)).
align 4
tls13_build_nonce:
	do
		let iv @ abi.arg0, seq @ abi.arg1, outp @ abi.arg2
		let idx @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

		// Copy iv[0..11] -> outp[0..11]
		t0 = mem64[iv + 0]
		mem64[outp + 0] = t0
		t0 = mem32[iv + 8]
		mem32[outp + 8] = t0:32

		// XOR big-endian seq into outp[4..11] (fixed 8-byte unroll: acyclic &
		// cross-ABI/optimizer equivalence-provable; byte-for-byte identical).
		t0 = mem8[outp + 11]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 11] = t0
		seq >>= 8
		t0 = mem8[outp + 10]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 10] = t0
		seq >>= 8
		t0 = mem8[outp + 9]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 9] = t0
		seq >>= 8
		t0 = mem8[outp + 8]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 8] = t0
		seq >>= 8
		t0 = mem8[outp + 7]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 7] = t0
		seq >>= 8
		t0 = mem8[outp + 6]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 6] = t0
		seq >>= 8
		t0 = mem8[outp + 5]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 5] = t0
		seq >>= 8
		t0 = mem8[outp + 4]
		t1 = seq
		t1 &= 0xff
		t0 ~= t1
		mem8[outp + 4] = t0
		ret
	end

// ---- RFC 8446 §5.2: seal(tr, inner_type, pt, pt_len, rec_out, rec_cap) -> (rec_len, ok) ----
align 4
seal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let tr_s @ abi.s0, type_s @ abi.s1, pt_s @ abi.s2
		let pt_len_s @ abi.s3, out_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ap: aes.AesGcmParams, nonce: u8[16], out_len: u64, ok: u64), align 16
			tr_s = a0
			type_s:32 = a1:32
			pt_s = a2
			pt_len_s = a3
			out_s = a4

			// Default failure return
			t0 = 0
			mem64[stack + frame.out_len] = t0
			mem64[stack + frame.ok] = t0

			// Validate active, inner_type in 1..255, pt_len <= TLS_MAX_PLAINTEXT, rec_cap >= pt_len + 22, seq != ~0
			t0 = mem32[tr_s + Tls13Traffic.active]
			if t0 ~= 0 then
				if type_s ~= 0 then
					if type_s <=u 255 then
						t0 = TLS_MAX_PLAINTEXT
						if pt_len_s <=u t0 then
							t0 = pt_len_s
							t0 += 22
							if a5 >=u t0 then
								t0 = mem64[tr_s + Tls13Traffic.seq]
								t1 = -2
								if t0 <u t1 then
									// Validate cipher suite (0x1301, 0x1302, 0x1303)
									a1 = mem32[tr_s + Tls13Traffic.cipher]
									a2 = 0
									t0 = TLS_AES_128_GCM_SHA256
									if a1 == t0 then
										a2 = 1
									else
										t0 = TLS_AES_256_GCM_SHA384
										if a1 == t0 then
											a2 = 1
										else
											t0 = TLS_CHACHA20_POLY1305_SHA256
											if a1 == t0 then
												a2 = 1
											end
										end
									end

									if a2 ~= 0 then
										// 1. Build 5-byte TLS 1.3 record header at out_s[0..4]
										t0 = TLS_CT_APPDATA
										mem8[out_s + 0] = t0
										t0 = 0x03
										mem8[out_s + 1] = t0
										mem8[out_s + 2] = t0
										t0 = pt_len_s
										t0 += 17
										t1 = t0
										t1 >>= 8
										mem8[out_s + 3] = t1
										mem8[out_s + 4] = t0

										// 2. Copy pt -> out_s + 5 (if not already in-place) and append inner_type
										a0 = out_s
										a0 += 5
										if pt_s ~= a0 then
											t0 = 0
											while t0 <u pt_len_s do
												t1 = mem8[pt_s + t0]
												mem8[a0 + t0] = t1
												t0 += 1
											end
										end
										mem8[a0 + pt_len_s] = type_s

										// 3. Construct 12-byte per-record nonce
										a0 = tr_s
										a0 += Tls13Traffic.iv
										a1 = mem64[tr_s + Tls13Traffic.seq]
										addr_stack @a2, frame.nonce
										invoke tls13_build_nonce

										// 4. Populate AEAD params (AesGcmParams and AeadParams share identical 64B layout)
										t0 = tr_s
										t0 += Tls13Traffic.key
										mem64[stack + frame.ap + aes.AesGcmParams.key] = t0
										addr_stack @t0, frame.nonce
										mem64[stack + frame.ap + aes.AesGcmParams.nonce] = t0
										mem64[stack + frame.ap + aes.AesGcmParams.aad] = out_s
										t0 = 5
										mem64[stack + frame.ap + aes.AesGcmParams.aad_len] = t0
										t0 = out_s
										t0 += 5
										mem64[stack + frame.ap + aes.AesGcmParams.src] = t0
										mem64[stack + frame.ap + aes.AesGcmParams.dst] = t0
										t1 = pt_len_s
										t1 += 1
										mem64[stack + frame.ap + aes.AesGcmParams.len] = t1
										t0 += t1
										mem64[stack + frame.ap + aes.AesGcmParams.tag] = t0

										// 5. Seal with selected AEAD cipher
										addr_stack @a0, frame.ap
										a1 = mem32[tr_s + Tls13Traffic.cipher]
										t0 = TLS_AES_128_GCM_SHA256
										if a1 == t0 then
											invoke aes.seal_128
										else
											t0 = TLS_AES_256_GCM_SHA384
											if a1 == t0 then
												invoke aes.seal_256
											else
												invoke cc.seal
											end
										end

										// Scrub nonce
										t0 = 0
										mem64[stack + frame.nonce + 0] = t0
										mem64[stack + frame.nonce + 8] = t0

										if rv0 ~= 0 then
											// Advance sequence number and record (pt_len + 22, 1)
											t0 = mem64[tr_s + Tls13Traffic.seq]
											t0 += 1
											mem64[tr_s + Tls13Traffic.seq] = t0
											t0 = pt_len_s
											t0 += 22
											mem64[stack + frame.out_len] = t0
											t0 = 1
											mem64[stack + frame.ok] = t0
										end
									end
								end
							end
						end
					end
				end
			end

			rv0 = mem64[stack + frame.out_len]
			rv1 = mem64[stack + frame.ok]
		end
		ret
	end

// ---- RFC 8446 §5.2: open(tr, rec, rec_len, pt_out, pt_cap, inner_type_out) -> (pt_len, ok) ----
align 4
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let tr_s @ abi.s0, rec_s @ abi.s1, inner_len_s @ abi.s2
		let pt_s @ abi.s3, cap_s @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ap: aes.AesGcmParams, nonce: u8[16], out_len: u64, ok: u64, type_out: u64), align 16
			tr_s = a0
			rec_s = a1
			inner_len_s = a2        // temporarily holds rec_len
			pt_s = a3
			cap_s = a4
			mem64[stack + frame.type_out] = a5

			// Default failure return
			t0 = 0
			mem64[stack + frame.out_len] = t0
			mem64[stack + frame.ok] = t0

			// Validate active, seq < 0xfffffffffffffffe, rec_len >= 22 (5 hdr + 1 inner_type + 16 tag)
			t0 = mem32[tr_s + Tls13Traffic.active]
			if t0 ~= 0 then
				t0 = mem64[tr_s + Tls13Traffic.seq]
				t1 = -2
				if t0 <u t1 then
					if inner_len_s >=u 22 then
						// Validate 5-byte TLS 1.3 outer record header: 0x17 0x03 0x03 be16(rec_len - 5)
						a0 = mem8[rec_s + 0]
						a1 = mem8[rec_s + 1]
						a2 = mem8[rec_s + 2]
						if a0 == TLS_CT_APPDATA then
							if a1 == 0x03 then
								if a2 == 0x03 then
									a3 = mem8[rec_s + 3]
									a3 <<= 8
									t0 = mem8[rec_s + 4]
									a3 |= t0                // a3 = frag_len from header

									t0 = inner_len_s
									t0 -= 5                 // expected frag_len = rec_len - 5
									if a3 == t0 then
										t1 = TLS_MAX_CIPHERTEXT
										if a3 <=u t1 then
											// inner_len_s = frag_len - 16 (>= 1 since rec_len >= 22)
											inner_len_s = a3
											inner_len_s -= 16

											if cap_s >=u inner_len_s then
												// Validate cipher suite (0x1301, 0x1302, 0x1303)
												a1 = mem32[tr_s + Tls13Traffic.cipher]
												a2 = 0
												t0 = TLS_AES_128_GCM_SHA256
												if a1 == t0 then
													a2 = 1
												else
													t0 = TLS_AES_256_GCM_SHA384
													if a1 == t0 then
														a2 = 1
													else
														t0 = TLS_CHACHA20_POLY1305_SHA256
														if a1 == t0 then
															a2 = 1
														end
													end
												end

												if a2 ~= 0 then
													// 1. Construct 12-byte per-record nonce
													a0 = tr_s
													a0 += Tls13Traffic.iv
													a1 = mem64[tr_s + Tls13Traffic.seq]
													addr_stack @a2, frame.nonce
													invoke tls13_build_nonce

													// 2. Populate AEAD params
													t0 = tr_s
													t0 += Tls13Traffic.key
													mem64[stack + frame.ap + aes.AesGcmParams.key] = t0
													addr_stack @t0, frame.nonce
													mem64[stack + frame.ap + aes.AesGcmParams.nonce] = t0
													mem64[stack + frame.ap + aes.AesGcmParams.aad] = rec_s
													t0 = 5
													mem64[stack + frame.ap + aes.AesGcmParams.aad_len] = t0
													t0 = rec_s
													t0 += 5
													mem64[stack + frame.ap + aes.AesGcmParams.src] = t0
													mem64[stack + frame.ap + aes.AesGcmParams.dst] = pt_s
													mem64[stack + frame.ap + aes.AesGcmParams.len] = inner_len_s
													t0 += inner_len_s
													mem64[stack + frame.ap + aes.AesGcmParams.tag] = t0

													// 3. Open with selected AEAD cipher
													addr_stack @a0, frame.ap
													a1 = mem32[tr_s + Tls13Traffic.cipher]
													t0 = TLS_AES_128_GCM_SHA256
													if a1 == t0 then
														invoke aes.open_128
													else
														t0 = TLS_AES_256_GCM_SHA384
														if a1 == t0 then
															invoke aes.open_256
														else
															invoke cc.open
														end
													end

													// Scrub nonce
													t0 = 0
													mem64[stack + frame.nonce + 0] = t0
													mem64[stack + frame.nonce + 8] = t0

													if rv0 ~= 0 then
														// 4. Strip trailing 0x00 padding to find non-zero inner content type
														a0 = inner_len_s
														a1 = 1
														while a1 ~= 0 do
															if a0 == 0 then
																a1 = 0
															else
																t0 = a0
																t0 -= 1
																t1 = mem8[pt_s + t0]
																if t1 == 0 then
																	a0 = t0
																else
																	a1 = 0
																end
															end
														end

														// Reject all-zero inner plaintext (RFC 8446 §5.4)
														if a0 ~= 0 then
															a0 -= 1
															t0 = TLS_MAX_PLAINTEXT
															if a0 <=u t0 then
																t1 = mem8[pt_s + a0]
																t0 = mem64[stack + frame.type_out]
																mem8[t0] = t1
																t0 = mem64[tr_s + Tls13Traffic.seq]
																t0 += 1
																mem64[tr_s + Tls13Traffic.seq] = t0
																mem64[stack + frame.out_len] = a0
																t0 = 1
																mem64[stack + frame.ok] = t0
															end
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end

			rv0 = mem64[stack + frame.out_len]
			rv1 = mem64[stack + frame.ok]
		end
		ret
	end

end
