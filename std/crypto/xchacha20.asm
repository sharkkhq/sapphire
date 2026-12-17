// std/crypto/xchacha20.asm — Layer 1: XChaCha20-Poly1305 AEAD & ChaCha8/12/20
// Draft-IRTF-CFRG-XChaCha (HChaCha20, XChaCha20, XChaCha20-Poly1305) + variable-round ChaCha.
// Dependencies: std/crypto/chacha20_poly1305.asm, std/crypto/ct.asm (zero OS, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/crypto/chacha20_poly1305.asm" as cc
import "std/crypto/ct.asm" as ct

// ---- Constants ----
KEY_SIZE = 32
NONCE_SIZE = 24
TAG_SIZE = 16
BLOCK_SIZE = 64

// ---- XChaCha20-Poly1305 AEAD Parameter Record (64 bytes, C layout) ----
struct XChaChaParams, layout=c
	key: u64 // +0   *const u8 (32 bytes)
	nonce: u64 // +8   *const u8 (24 bytes)
	aad: u64 // +16  *const u8 (aad_len bytes)
	aad_len: u64 // +24  usize
	src: u64 // +32  *const u8 (len bytes)
	dst: u64 // +40  *u8 (len bytes)
	len: u64 // +48  usize
	tag: u64 // +56  *u8 / *const u8 (16 bytes)
end
assert XChaChaParams.SIZE == 64
assert XChaChaParams.key == 0
assert XChaChaParams.nonce == 8
assert XChaChaParams.aad == 16
assert XChaChaParams.aad_len == 24
assert XChaChaParams.src == 32
assert XChaChaParams.dst == 40
assert XChaChaParams.len == 48
assert XChaChaParams.tag == 56

// ---- XChaCha20 Stream XOR Parameter Record (48 bytes, C layout) ----
struct XChaChaStreamParams, layout=c
	key: u64 // +0   *const u8 (32 bytes)
	nonce: u64 // +8   *const u8 (24 bytes)
	src: u64 // +16  *const u8 (len bytes)
	dst: u64 // +24  *u8 (len bytes)
	len: u64 // +32  usize
	counter: u32 // +40  u32 initial block counter
	pad0: u32 // +44  alignment padding (0)
end
assert XChaChaStreamParams.SIZE == 48
assert XChaChaStreamParams.key == 0
assert XChaChaStreamParams.nonce == 8
assert XChaChaStreamParams.src == 16
assert XChaChaStreamParams.dst == 24
assert XChaChaStreamParams.len == 32
assert XChaChaStreamParams.counter == 40
assert XChaChaStreamParams.pad0 == 44

// ---- Variable-Round ChaCha8/12/20 Stream Parameter Record (48 bytes, C layout) ----
struct ChaChaRoundsParams, layout=c
	key: u64 // +0   *const u8 (32 bytes)
	nonce: u64 // +8   *const u8 (12 bytes)
	src: u64 // +16  *const u8 (len bytes)
	dst: u64 // +24  *u8 (len bytes)
	len: u64 // +32  usize
	counter: u32 // +40  u32 initial block counter
	rounds: u32 // +44  u32 rounds (8, 12, or 20; 0 defaults to 20)
end
assert ChaChaRoundsParams.SIZE == 48
assert ChaChaRoundsParams.key == 0
assert ChaChaRoundsParams.nonce == 8
assert ChaChaRoundsParams.src == 16
assert ChaChaRoundsParams.dst == 24
assert ChaChaRoundsParams.len == 32
assert ChaChaRoundsParams.counter == 40
assert ChaChaRoundsParams.rounds == 44

// ============================================================================
// Contracts
// ============================================================================

contract _chacha_double_rounds
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function hchacha20(key32: *const u8, nonce16: *const u8, out32: *u8)
contract hchacha20
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function stream_xor_rounds(p: *const ChaChaRoundsParams)
contract stream_xor_rounds
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function stream_xor(p: *const XChaChaStreamParams)
contract stream_xor
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function seal(p: *const XChaChaParams): bool
contract seal
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 992
	stack_net 0
end

// hydro: function open(p: *const XChaChaParams): bool
contract open
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 992
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Internal: _chacha_double_rounds(state64: *u32, double_rounds: u64)
align 4
_chacha_double_rounds:
	do
		let st_in @ abi.arg0, dr_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let st @ abi.s0, cnt @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			st := st_in
			cnt := dr_in
			while cnt ~= 0 do
				// Column rounds: (0,4,8,12), (1,5,9,13), (2,6,10,14), (3,7,11,15)
				a0 := st
				movi @a1, 0x30201000
				invoke cc.chacha20_qround
				a0 := st
				movi @a1, 0x34241404
				invoke cc.chacha20_qround
				a0 := st
				movi @a1, 0x38281808
				invoke cc.chacha20_qround
				a0 := st
				movi @a1, 0x3c2c1c0c
				invoke cc.chacha20_qround

				// Diagonal rounds: (0,5,10,15), (1,6,11,12), (2,7,8,13), (3,4,9,14)
				a0 := st
				movi @a1, 0x3c281400
				invoke cc.chacha20_qround
				a0 := st
				movi @a1, 0x302c1804
				invoke cc.chacha20_qround
				a0 := st
				movi @a1, 0x34201c08
				invoke cc.chacha20_qround
				a0 := st
				movi @a1, 0x3824100c
				invoke cc.chacha20_qround

				cnt -= 1
			end
		end
		ret
	end

// draft-irtf-cfrg-xchacha §2.2: hchacha20(key32, nonce16, out32)
align 4
hchacha20:
	do
		let key_in @ abi.arg0, nonce_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0
		frame save abi.lr, abi.s0, locals(st: u32[16]), align 16
			out_s := out_in

			// Constants: "expand 32-byte k"
			movi @t0, 0x61707865
			mem32[stack + frame.st + 0] = t0:32
			movi @t0, 0x3320646e
			mem32[stack + frame.st + 4] = t0:32
			movi @t0, 0x79622d32
			mem32[stack + frame.st + 8] = t0:32
			movi @t0, 0x6b206574
			mem32[stack + frame.st + 12] = t0:32

			// Key (32 bytes -> words 4..11)
			addr_stack @a2, frame.st
			a2 += 16
			t0 = 0
			while t0 <u 32 do
				t1 = mem32[key_in + t0]
				mem32[a2 + t0] = t1:32
				t0 += 4
			end

			// Nonce (16 bytes -> words 12..15)
			addr_stack @a2, frame.st
			a2 += 48
			t0 = 0
			while t0 <u 16 do
				t1 = mem32[nonce_in + t0]
				mem32[a2 + t0] = t1:32
				t0 += 4
			end

			// 20 rounds (10 double rounds), no final state addition
			addr_stack @a0, frame.st
			a1 = 10
			invoke _chacha_double_rounds

			// Output words 0..3 and 12..15
			t0 = mem32[stack + frame.st + 0]
			mem32[out_s + 0] = t0:32
			t0 = mem32[stack + frame.st + 4]
			mem32[out_s + 4] = t0:32
			t0 = mem32[stack + frame.st + 8]
			mem32[out_s + 8] = t0:32
			t0 = mem32[stack + frame.st + 12]
			mem32[out_s + 12] = t0:32

			t0 = mem32[stack + frame.st + 48]
			mem32[out_s + 16] = t0:32
			t0 = mem32[stack + frame.st + 52]
			mem32[out_s + 20] = t0:32
			t0 = mem32[stack + frame.st + 56]
			mem32[out_s + 24] = t0:32
			t0 = mem32[stack + frame.st + 60]
			mem32[out_s + 28] = t0:32

			// Scrub state on stack
			addr_stack @a0, frame.st
			a1 = 64
			invoke ct.memzero
		end
		ret
	end

// Variable-round ChaCha8 / ChaCha12 / ChaCha20 stream XOR
align 4
stream_xor_rounds:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, rem @ abi.s1, src_p @ abi.s2, dst_p @ abi.s3, ctr @ abi.s4
		if p_in == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(init: u32[16], work: u32[16], dr: u64), align 16
			p := p_in
			src_p = mem64[p + ChaChaRoundsParams.src]
			dst_p = mem64[p + ChaChaRoundsParams.dst]
			rem = mem64[p + ChaChaRoundsParams.len]
			ctr = mem32[p + ChaChaRoundsParams.counter]

			t0 = mem32[p + ChaChaRoundsParams.rounds]
			if t0 == 0 then
				t0 = 20
			end
			t0 >>= 1
			if t0 == 0 then
				t0 = 1
			end
			mem64[stack + frame.dr] = t0

			// Build base state in frame.init
			movi @t0, 0x61707865
			mem32[stack + frame.init + 0] = t0:32
			movi @t0, 0x3320646e
			mem32[stack + frame.init + 4] = t0:32
			movi @t0, 0x79622d32
			mem32[stack + frame.init + 8] = t0:32
			movi @t0, 0x6b206574
			mem32[stack + frame.init + 12] = t0:32

			a0 = mem64[p + ChaChaRoundsParams.key]
			addr_stack @a1, frame.init
			a1 += 16
			t0 = 0
			while t0 <u 32 do
				t1 = mem32[a0 + t0]
				mem32[a1 + t0] = t1:32
				t0 += 4
			end

			a0 = mem64[p + ChaChaRoundsParams.nonce]
			t0 = mem32[a0 + 0]
			mem32[stack + frame.init + 52] = t0:32
			t0 = mem32[a0 + 4]
			mem32[stack + frame.init + 56] = t0:32
			t0 = mem32[a0 + 8]
			mem32[stack + frame.init + 60] = t0:32

			while rem ~= 0 do
				mem32[stack + frame.init + 48] = ctr:32
				// Copy init -> work
				addr_stack @a0, frame.init
				addr_stack @a1, frame.work
				t0 = 0
				while t0 <u 64 do
					t1 = mem32[a0 + t0]
					mem32[a1 + t0] = t1:32
					t0 += 4
				end

				addr_stack @a0, frame.work
				a1 = mem64[stack + frame.dr]
				invoke _chacha_double_rounds

				// Add initial state mod 2^32
				addr_stack @a0, frame.init
				addr_stack @a1, frame.work
				t0 = 0
				while t0 <u 64 do
					t1 = mem32[a1 + t0]
					a2 = mem32[a0 + t0]
					t1:32 += a2:32
					mem32[a1 + t0] = t1:32
					t0 += 4
				end

				// XOR min(rem, 64) bytes
				a0 = 64
				if rem <u a0 then
					a0 := rem
				end
				addr_stack @a1, frame.work
				t0 = 0
				while t0 <u a0 do
					t1 = mem8[src_p + t0]
					a2 = mem8[a1 + t0]
					t1 ^= a2
					mem8[dst_p + t0] = t1
					t0 += 1
				end

				src_p += a0
				dst_p += a0
				rem -= a0
				ctr:32 += 1
			end

			addr_stack @a0, frame.init
			a1 = 64
			invoke ct.memzero
			addr_stack @a0, frame.work
			a1 = 64
			invoke ct.memzero
		end
		ret
	end

// draft-irtf-cfrg-xchacha §2.3: XChaCha20 stream XOR (24-byte nonce)
align 4
stream_xor:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let p @ abi.s0
		if p_in == 0 then
			ret
		end
		frame save abi.lr, abi.s0, locals(subkey: u8[32], nonce12: u8[12], sxp: cc.StreamXorParams), align 16
			p := p_in

			// subkey = HChaCha20(key, nonce[0..16])
			a0 = mem64[p + XChaChaStreamParams.key]
			a1 = mem64[p + XChaChaStreamParams.nonce]
			addr_stack @a2, frame.subkey
			invoke hchacha20

			// nonce12 = 0x00000000 || nonce[16..24]
			t0 = 0
			mem32[stack + frame.nonce12 + 0] = t0:32
			a1 = mem64[p + XChaChaStreamParams.nonce]
			t0 = mem64[a1 + 16]
			mem64[stack + frame.nonce12 + 4] = t0

			addr_stack @a0, frame.sxp
			addr_stack @t0, frame.subkey
			mem64[a0 + cc.StreamXorParams.key] = t0
			addr_stack @t0, frame.nonce12
			mem64[a0 + cc.StreamXorParams.nonce] = t0
			t0 = mem64[p + XChaChaStreamParams.src]
			mem64[a0 + cc.StreamXorParams.src] = t0
			t0 = mem64[p + XChaChaStreamParams.dst]
			mem64[a0 + cc.StreamXorParams.dst] = t0
			t0 = mem64[p + XChaChaStreamParams.len]
			mem64[a0 + cc.StreamXorParams.len] = t0
			t0 = mem32[p + XChaChaStreamParams.counter]
			mem32[a0 + cc.StreamXorParams.counter] = t0:32
			t0 = 0
			mem32[a0 + cc.StreamXorParams.pad0] = t0:32
			invoke cc.stream_xor

			addr_stack @a0, frame.subkey
			a1 = 32
			invoke ct.memzero
		end
		ret
	end

// draft-irtf-cfrg-xchacha §2.4: XChaCha20-Poly1305 AEAD seal
align 4
seal:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0
		let p @ abi.s0, ok @ abi.s1
		if p_in == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.key]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.nonce]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.tag]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.aad_len]
		if t0 ~= 0 then
			t0 = mem64[p_in + XChaChaParams.aad]
			if t0 == 0 then
				rv = 0
				ret
			end
		end
		t0 = mem64[p_in + XChaChaParams.len]
		if t0 ~= 0 then
			t0 = mem64[p_in + XChaChaParams.src]
			if t0 == 0 then
				rv = 0
				ret
			end
			t0 = mem64[p_in + XChaChaParams.dst]
			if t0 == 0 then
				rv = 0
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, locals(subkey: u8[32], nonce12: u8[12], ap: cc.AeadParams), align 16
			p := p_in

			// subkey = HChaCha20(key, nonce[0..16])
			a0 = mem64[p + XChaChaParams.key]
			a1 = mem64[p + XChaChaParams.nonce]
			addr_stack @a2, frame.subkey
			invoke hchacha20

			// nonce12 = 0x00000000 || nonce[16..24]
			t0 = 0
			mem32[stack + frame.nonce12 + 0] = t0:32
			a1 = mem64[p + XChaChaParams.nonce]
			t0 = mem64[a1 + 16]
			mem64[stack + frame.nonce12 + 4] = t0

			// Delegate to RFC 8439 ChaCha20-Poly1305 seal
			addr_stack @a0, frame.ap
			addr_stack @t0, frame.subkey
			mem64[a0 + cc.AeadParams.key] = t0
			addr_stack @t0, frame.nonce12
			mem64[a0 + cc.AeadParams.nonce] = t0
			t0 = mem64[p + XChaChaParams.aad]
			mem64[a0 + cc.AeadParams.aad] = t0
			t0 = mem64[p + XChaChaParams.aad_len]
			mem64[a0 + cc.AeadParams.aad_len] = t0
			t0 = mem64[p + XChaChaParams.src]
			mem64[a0 + cc.AeadParams.src] = t0
			t0 = mem64[p + XChaChaParams.dst]
			mem64[a0 + cc.AeadParams.dst] = t0
			t0 = mem64[p + XChaChaParams.len]
			mem64[a0 + cc.AeadParams.len] = t0
			t0 = mem64[p + XChaChaParams.tag]
			mem64[a0 + cc.AeadParams.tag] = t0
			invoke cc.seal
			ok := rv

			addr_stack @a0, frame.subkey
			a1 = 32
			invoke ct.memzero

			rv := ok
		end
		ret
	end

// draft-irtf-cfrg-xchacha §2.4: XChaCha20-Poly1305 AEAD open (constant-time verify + wipe on fail)
align 4
open:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let p @ abi.s0, ok @ abi.s1
		if p_in == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.key]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.nonce]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.tag]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + XChaChaParams.aad_len]
		if t0 ~= 0 then
			t0 = mem64[p_in + XChaChaParams.aad]
			if t0 == 0 then
				rv = 0
				ret
			end
		end
		t0 = mem64[p_in + XChaChaParams.len]
		if t0 ~= 0 then
			t0 = mem64[p_in + XChaChaParams.src]
			if t0 == 0 then
				rv = 0
				ret
			end
			t0 = mem64[p_in + XChaChaParams.dst]
			if t0 == 0 then
				rv = 0
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, locals(subkey: u8[32], nonce12: u8[12], otk: u8[64], pst: cc.Poly1305State, lens: u8[16], calc_tag: u8[16], sxp: cc.StreamXorParams), align 16
			p := p_in

			// 1. Derive subkey and 12-byte nonce
			a0 = mem64[p + XChaChaParams.key]
			a1 = mem64[p + XChaChaParams.nonce]
			addr_stack @a2, frame.subkey
			invoke hchacha20

			t0 = 0
			mem32[stack + frame.nonce12 + 0] = t0:32
			a1 = mem64[p + XChaChaParams.nonce]
			t0 = mem64[a1 + 16]
			mem64[stack + frame.nonce12 + 4] = t0

			// 2. One-time Poly1305 key using block counter 0
			addr_stack @a0, frame.subkey
			a1 = 0
			addr_stack @a2, frame.nonce12
			addr_stack @a3, frame.otk
			invoke cc.block

			// 3. Compute expected Poly1305 tag over aad || pad16 || ciphertext || pad16 || lens
			addr_stack @a0, frame.pst
			addr_stack @a1, frame.otk
			invoke cc.poly1305_init

			addr_stack @a0, frame.pst
			a1 = mem64[p + XChaChaParams.aad]
			a2 = mem64[p + XChaChaParams.aad_len]
			invoke cc.poly1305_update_padded

			addr_stack @a0, frame.pst
			a1 = mem64[p + XChaChaParams.src]
			a2 = mem64[p + XChaChaParams.len]
			invoke cc.poly1305_update_padded

			addr_stack @a0, frame.lens
			t0 = mem64[p + XChaChaParams.aad_len]
			mem64[a0 + 0] = t0
			t0 = mem64[p + XChaChaParams.len]
			mem64[a0 + 8] = t0

			addr_stack @a0, frame.pst
			addr_stack @a1, frame.lens
			a2 = 16
			invoke cc.poly1305_update_padded

			addr_stack @a0, frame.pst
			addr_stack @a1, frame.calc_tag
			invoke cc.poly1305_finish

			// Scrub one-time key
			addr_stack @a0, frame.otk
			a1 = 64
			invoke ct.memzero

			// 4. Constant-time tag comparison via ct.eq
			a0 = mem64[p + XChaChaParams.tag]
			addr_stack @a1, frame.calc_tag
			a2 = 16
			invoke ct.eq
			ok := rv

			if ok == 0 then
				// Wipe plaintext buffer on authentication failure
				a0 = mem64[p + XChaChaParams.dst]
				a1 = mem64[p + XChaChaParams.len]
				invoke ct.memzero
			else
				// Decrypt ciphertext -> plaintext starting at counter 1
				addr_stack @a0, frame.sxp
				addr_stack @t0, frame.subkey
				mem64[a0 + cc.StreamXorParams.key] = t0
				addr_stack @t0, frame.nonce12
				mem64[a0 + cc.StreamXorParams.nonce] = t0
				t0 = mem64[p + XChaChaParams.src]
				mem64[a0 + cc.StreamXorParams.src] = t0
				t0 = mem64[p + XChaChaParams.dst]
				mem64[a0 + cc.StreamXorParams.dst] = t0
				t0 = mem64[p + XChaChaParams.len]
				mem64[a0 + cc.StreamXorParams.len] = t0
				t0 = 1
				mem32[a0 + cc.StreamXorParams.counter] = t0:32
				t0 = 0
				mem32[a0 + cc.StreamXorParams.pad0] = t0:32
				invoke cc.stream_xor
			end

			// Scrub subkey and calculated tag
			addr_stack @a0, frame.subkey
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.calc_tag
			a1 = 16
			invoke ct.memzero

			rv := ok
		end
		ret
	end

end
