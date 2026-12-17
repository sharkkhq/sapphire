// std/crypto/salsa20.asm — Layer 1: Salsa20 / HSalsa20 / XSalsa20 & NaCl secretbox
// Dependencies: std/crypto/chacha20_poly1305.asm, std/crypto/ct.asm (zero OS, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/crypto/chacha20_poly1305.asm" as cc
import "std/crypto/ct.asm" as ct

// ---- Constants ----
KEY_SIZE = 32
NONCE_SIZE = 8
XNONCE_SIZE = 24
TAG_SIZE = 16
BLOCK_SIZE = 64

// ---- Salsa20 / XSalsa20 Stream Parameter Record (48 bytes, C layout) ----
struct SalsaStreamParams, layout=c
	key: u64 // +0   *const u8 (32 bytes)
	nonce: u64 // +8   *const u8 (8 bytes for salsa20_xor, 24 bytes for xsalsa20_xor)
	src: u64 // +16  *const u8 (len bytes)
	dst: u64 // +24  *u8 (len bytes)
	len: u64 // +32  usize
	counter: u64 // +40  u64 initial 64-bit block counter
end
assert SalsaStreamParams.SIZE == 48
assert SalsaStreamParams.key == 0
assert SalsaStreamParams.nonce == 8
assert SalsaStreamParams.src == 16
assert SalsaStreamParams.dst == 24
assert SalsaStreamParams.len == 32
assert SalsaStreamParams.counter == 40

// ---- NaCl secretbox Parameter Record (48 bytes, C layout) ----
struct SecretboxParams, layout=c
	key: u64 // +0   *const u8 (32 bytes)
	nonce: u64 // +8   *const u8 (24 bytes)
	src: u64 // +16  *const u8 (len bytes)
	dst: u64 // +24  *u8 (len bytes)
	len: u64 // +32  usize
	tag: u64 // +40  *u8 / *const u8 (16 bytes detached Poly1305 MAC)
end
assert SecretboxParams.SIZE == 48
assert SecretboxParams.key == 0
assert SecretboxParams.nonce == 8
assert SecretboxParams.src == 16
assert SecretboxParams.dst == 24
assert SecretboxParams.len == 32
assert SecretboxParams.tag == 40

// ============================================================================
// Contracts
// ============================================================================

contract _salsa_qround
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _salsa_double_rounds
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function core(in64: *const u8, out64: *u8, rounds: u32)
contract core
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function hsalsa20(key32: *const u8, nonce16: *const u8, out32: *u8)
contract hsalsa20
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function stream_xor(p: *const SalsaStreamParams)
contract stream_xor
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

// hydro: function xsalsa20_xor(p: *const SalsaStreamParams)
contract xsalsa20_xor
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function secretbox_seal(p: *const SecretboxParams): bool
contract secretbox_seal
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// hydro: function secretbox_open(p: *const SecretboxParams): bool
contract secretbox_open
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 800
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Internal: _salsa_qround(st, packed_offs)
// packed_offs = oa | (ob << 8) | (oc << 16) | (od << 24) (byte offsets)
align 4
_salsa_qround:
	do
		let st @ abi.arg0, packed @ abi.arg1
		let oa @ abi.arg1, ob @ abi.arg2, oc @ abi.arg3, od @ abi.t0
		let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, tmp @ abi.s4
		let t1 @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			od := packed
			od >>= 24
			oc := packed
			oc >>= 16
			oc &= 0xff
			ob := packed
			ob >>= 8
			ob &= 0xff
			oa &= 0xff

			va = mem32[st + oa]
			vb = mem32[st + ob]
			vc = mem32[st + oc]
			vd = mem32[st + od]

			// b ^= rotl32(a + d, 7)
			tmp:32 := va:32
			tmp:32 += vd:32
			t1:32 := tmp:32
			tmp:32 <<= 7
			t1:32 >>= 25
			tmp:32 |= t1:32
			vb:32 ^= tmp:32

			// c ^= rotl32(b + a, 9)
			tmp:32 := vb:32
			tmp:32 += va:32
			t1:32 := tmp:32
			tmp:32 <<= 9
			t1:32 >>= 23
			tmp:32 |= t1:32
			vc:32 ^= tmp:32

			// d ^= rotl32(c + b, 13)
			tmp:32 := vc:32
			tmp:32 += vb:32
			t1:32 := tmp:32
			tmp:32 <<= 13
			t1:32 >>= 19
			tmp:32 |= t1:32
			vd:32 ^= tmp:32

			// a ^= rotl32(d + c, 18)
			tmp:32 := vd:32
			tmp:32 += vc:32
			t1:32 := tmp:32
			tmp:32 <<= 18
			t1:32 >>= 14
			tmp:32 |= t1:32
			va:32 ^= tmp:32

			mem32[st + oa] = va:32
			mem32[st + ob] = vb:32
			mem32[st + oc] = vc:32
			mem32[st + od] = vd:32
		end
		ret
	end

// Internal: _salsa_double_rounds(st: *u32, double_rounds: u64)
align 4
_salsa_double_rounds:
	do
		let st_in @ abi.arg0, dr_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let st @ abi.s0, cnt @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			st := st_in
			cnt := dr_in
			while cnt ~= 0 do
				// Column rounds: (0,4,8,12), (5,9,13,1), (10,14,2,6), (15,3,7,11)
				a0 := st
				movi @a1, 0x30201000
				invoke _salsa_qround
				a0 := st
				movi @a1, 0x04342414
				invoke _salsa_qround
				a0 := st
				movi @a1, 0x18083828
				invoke _salsa_qround
				a0 := st
				movi @a1, 0x2c1c0c3c
				invoke _salsa_qround

				// Row rounds: (0,1,2,3), (5,6,7,4), (10,11,8,9), (15,12,13,14)
				a0 := st
				movi @a1, 0x0c080400
				invoke _salsa_qround
				a0 := st
				movi @a1, 0x101c1814
				invoke _salsa_qround
				a0 := st
				movi @a1, 0x24202c28
				invoke _salsa_qround
				a0 := st
				movi @a1, 0x3834303c
				invoke _salsa_qround

				cnt -= 1
			end
		end
		ret
	end

// Salsa20/r core function (r = 8, 12, or 20; 0 defaults to 20)
align 4
core:
	do
		let in_in @ abi.arg0, out_in @ abi.arg1, r_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let in_s @ abi.s0, out_s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(st: u32[16]), align 16
			in_s := in_in
			out_s := out_in

			// Copy input to working state
			addr_stack @a0, frame.st
			t0 = 0
			while t0 <u 64 do
				t1 = mem32[in_s + t0]
				mem32[a0 + t0] = t1:32
				t0 += 4
			end

			a1:32 := r_in:32
			if a1 == 0 then
				a1 = 20
			end
			a1 >>= 1
			if a1 == 0 then
				a1 = 1
			end
			addr_stack @a0, frame.st
			invoke _salsa_double_rounds

			// out[i] = st[i] + in[i] (mod 2^32)
			addr_stack @a0, frame.st
			t0 = 0
			while t0 <u 64 do
				t1 = mem32[a0 + t0]
				a2 = mem32[in_s + t0]
				t1:32 += a2:32
				mem32[out_s + t0] = t1:32
				t0 += 4
			end

			addr_stack @a0, frame.st
			a1 = 64
			invoke ct.memzero
		end
		ret
	end

// HSalsa20(key32, nonce16, out32)
align 4
hsalsa20:
	do
		let key_in @ abi.arg0, nonce_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let out_s @ abi.s0
		frame save abi.lr, abi.s0, locals(st: u32[16]), align 16
			out_s := out_in

			// Constants at words 0, 5, 10, 15
			movi @t0, 0x61707865
			mem32[stack + frame.st + 0] = t0:32
			movi @t0, 0x3320646e
			mem32[stack + frame.st + 20] = t0:32
			movi @t0, 0x79622d32
			mem32[stack + frame.st + 40] = t0:32
			movi @t0, 0x6b206574
			mem32[stack + frame.st + 60] = t0:32

			// Key[0..16] -> words 1..4
			addr_stack @a2, frame.st
			a2 += 4
			t0 = 0
			while t0 <u 16 do
				t1 = mem32[key_in + t0]
				mem32[a2 + t0] = t1:32
				t0 += 4
			end

			// Key[16..32] -> words 11..14
			key_in += 16
			addr_stack @a2, frame.st
			a2 += 44
			t0 = 0
			while t0 <u 16 do
				t1 = mem32[key_in + t0]
				mem32[a2 + t0] = t1:32
				t0 += 4
			end

			// Nonce[0..16] -> words 6..9
			addr_stack @a2, frame.st
			a2 += 24
			t0 = 0
			while t0 <u 16 do
				t1 = mem32[nonce_in + t0]
				mem32[a2 + t0] = t1:32
				t0 += 4
			end

			// 10 double rounds (no final addition)
			addr_stack @a0, frame.st
			a1 = 10
			invoke _salsa_double_rounds

			// Output words 0, 5, 10, 15, 6, 7, 8, 9
			t0 = mem32[stack + frame.st + 0]
			mem32[out_s + 0] = t0:32
			t0 = mem32[stack + frame.st + 20]
			mem32[out_s + 4] = t0:32
			t0 = mem32[stack + frame.st + 40]
			mem32[out_s + 8] = t0:32
			t0 = mem32[stack + frame.st + 60]
			mem32[out_s + 12] = t0:32
			t0 = mem32[stack + frame.st + 24]
			mem32[out_s + 16] = t0:32
			t0 = mem32[stack + frame.st + 28]
			mem32[out_s + 20] = t0:32
			t0 = mem32[stack + frame.st + 32]
			mem32[out_s + 24] = t0:32
			t0 = mem32[stack + frame.st + 36]
			mem32[out_s + 28] = t0:32

			addr_stack @a0, frame.st
			a1 = 64
			invoke ct.memzero
		end
		ret
	end

// Salsa20 stream XOR (8-byte nonce, 64-bit block counter)
align 4
stream_xor:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, rem @ abi.s1, src_p @ abi.s2, dst_p @ abi.s3, ctr @ abi.s4
		if p_in == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(blk: u32[16], ks: u8[64]), align 16
			p := p_in
			src_p = mem64[p + SalsaStreamParams.src]
			dst_p = mem64[p + SalsaStreamParams.dst]
			rem = mem64[p + SalsaStreamParams.len]
			ctr = mem64[p + SalsaStreamParams.counter]

			// Constants at words 0, 5, 10, 15
			movi @t0, 0x61707865
			mem32[stack + frame.blk + 0] = t0:32
			movi @t0, 0x3320646e
			mem32[stack + frame.blk + 20] = t0:32
			movi @t0, 0x79622d32
			mem32[stack + frame.blk + 40] = t0:32
			movi @t0, 0x6b206574
			mem32[stack + frame.blk + 60] = t0:32

			// Key[0..16] -> words 1..4, Key[16..32] -> words 11..14
			a0 = mem64[p + SalsaStreamParams.key]
			addr_stack @a1, frame.blk
			a1 += 4
			t0 = 0
			while t0 <u 16 do
				t1 = mem32[a0 + t0]
				mem32[a1 + t0] = t1:32
				t0 += 4
			end
			a0 += 16
			addr_stack @a1, frame.blk
			a1 += 44
			t0 = 0
			while t0 <u 16 do
				t1 = mem32[a0 + t0]
				mem32[a1 + t0] = t1:32
				t0 += 4
			end

			// Nonce[0..8] -> words 6..7
			a0 = mem64[p + SalsaStreamParams.nonce]
			t0 = mem32[a0 + 0]
			mem32[stack + frame.blk + 24] = t0:32
			t0 = mem32[a0 + 4]
			mem32[stack + frame.blk + 28] = t0:32

			while rem ~= 0 do
				// 64-bit block counter -> words 8..9 (little-endian)
				mem64[stack + frame.blk + 32] = ctr

				addr_stack @a0, frame.blk
				addr_stack @a1, frame.ks
				a2 = 20
				invoke core

				a0 = 64
				if rem <u a0 then
					a0 := rem
				end
				addr_stack @a1, frame.ks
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
				ctr += 1
			end

			addr_stack @a0, frame.blk
			a1 = 64
			invoke ct.memzero
			addr_stack @a0, frame.ks
			a1 = 64
			invoke ct.memzero
		end
		ret
	end

// XSalsa20 stream XOR (24-byte nonce, 64-bit block counter)
align 4
xsalsa20_xor:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let p @ abi.s0
		if p_in == 0 then
			ret
		end
		frame save abi.lr, abi.s0, locals(subkey: u8[32], sp: SalsaStreamParams), align 16
			p := p_in

			// subkey = HSalsa20(key, nonce[0..16])
			a0 = mem64[p + SalsaStreamParams.key]
			a1 = mem64[p + SalsaStreamParams.nonce]
			addr_stack @a2, frame.subkey
			invoke hsalsa20

			addr_stack @a0, frame.sp
			addr_stack @t0, frame.subkey
			mem64[a0 + SalsaStreamParams.key] = t0
			t0 = mem64[p + SalsaStreamParams.nonce]
			t0 += 16
			mem64[a0 + SalsaStreamParams.nonce] = t0
			t0 = mem64[p + SalsaStreamParams.src]
			mem64[a0 + SalsaStreamParams.src] = t0
			t0 = mem64[p + SalsaStreamParams.dst]
			mem64[a0 + SalsaStreamParams.dst] = t0
			t0 = mem64[p + SalsaStreamParams.len]
			mem64[a0 + SalsaStreamParams.len] = t0
			t0 = mem64[p + SalsaStreamParams.counter]
			mem64[a0 + SalsaStreamParams.counter] = t0
			invoke stream_xor

			addr_stack @a0, frame.subkey
			a1 = 32
			invoke ct.memzero
		end
		ret
	end

// NaCl crypto_secretbox_xsalsa20poly1305 seal (detached 16-byte tag)
align 4
secretbox_seal:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, len_s @ abi.s1, n_s @ abi.s2
		if p_in == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.key]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.nonce]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.tag]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.len]
		if t0 ~= 0 then
			t0 = mem64[p_in + SecretboxParams.src]
			if t0 == 0 then
				rv = 0
				ret
			end
			t0 = mem64[p_in + SecretboxParams.dst]
			if t0 == 0 then
				rv = 0
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(subkey: u8[32], blk0: u32[16], ks0: u8[64], sp: SalsaStreamParams), align 16
			p := p_in
			len_s = mem64[p + SecretboxParams.len]

			// 1. subkey = HSalsa20(key, nonce[0..16])
			a0 = mem64[p + SecretboxParams.key]
			a1 = mem64[p + SecretboxParams.nonce]
			addr_stack @a2, frame.subkey
			invoke hsalsa20

			// 2. Generate block 0 keystream: ks0[0..32] = Poly1305 otk, ks0[32..64] = first 32 bytes of cipher stream
			addr_stack @a1, frame.blk0
			movi @t0, 0x61707865
			mem32[a1 + 0] = t0:32
			movi @t0, 0x3320646e
			mem32[a1 + 20] = t0:32
			movi @t0, 0x79622d32
			mem32[a1 + 40] = t0:32
			movi @t0, 0x6b206574
			mem32[a1 + 60] = t0:32

			addr_stack @a0, frame.subkey
			t0 = mem32[a0 + 0]
			mem32[a1 + 4] = t0:32
			t0 = mem32[a0 + 4]
			mem32[a1 + 8] = t0:32
			t0 = mem32[a0 + 8]
			mem32[a1 + 12] = t0:32
			t0 = mem32[a0 + 12]
			mem32[a1 + 16] = t0:32
			t0 = mem32[a0 + 16]
			mem32[a1 + 44] = t0:32
			t0 = mem32[a0 + 20]
			mem32[a1 + 48] = t0:32
			t0 = mem32[a0 + 24]
			mem32[a1 + 52] = t0:32
			t0 = mem32[a0 + 28]
			mem32[a1 + 56] = t0:32

			a0 = mem64[p + SecretboxParams.nonce]
			t0 = mem32[a0 + 16]
			mem32[a1 + 24] = t0:32
			t0 = mem32[a0 + 20]
			mem32[a1 + 28] = t0:32
			t0 = 0
			mem64[a1 + 32] = t0

			addr_stack @a0, frame.blk0
			addr_stack @a1, frame.ks0
			a2 = 20
			invoke core

			// 3. Encrypt first min(len, 32) bytes with ks0[32..64]
			n_s = 32
			if len_s <u n_s then
				n_s := len_s
			end
			a1 = mem64[p + SecretboxParams.src]
			a2 = mem64[p + SecretboxParams.dst]
			addr_stack @a3, frame.ks0
			a3 += 32
			t0 = 0
			while t0 <u n_s do
				t1 = mem8[a1 + t0]
				a0 = mem8[a3 + t0]
				t1 ^= a0
				mem8[a2 + t0] = t1
				t0 += 1
			end

			// 4. Encrypt remaining bytes (if len > 32) starting at counter 1
			if len_s >u 32 then
				addr_stack @a0, frame.sp
				addr_stack @t0, frame.subkey
				mem64[a0 + SalsaStreamParams.key] = t0
				t0 = mem64[p + SecretboxParams.nonce]
				t0 += 16
				mem64[a0 + SalsaStreamParams.nonce] = t0
				t0 = mem64[p + SecretboxParams.src]
				t0 += 32
				mem64[a0 + SalsaStreamParams.src] = t0
				t0 = mem64[p + SecretboxParams.dst]
				t0 += 32
				mem64[a0 + SalsaStreamParams.dst] = t0
				t0 := len_s
				t0 -= 32
				mem64[a0 + SalsaStreamParams.len] = t0
				t0 = 1
				mem64[a0 + SalsaStreamParams.counter] = t0
				invoke stream_xor
			end

			// 5. Poly1305 MAC over ciphertext dst[0..len) using ks0[0..32]
			addr_stack @a0, frame.ks0
			a1 = mem64[p + SecretboxParams.dst]
			a2 := len_s
			a3 = mem64[p + SecretboxParams.tag]
			invoke cc.mac

			// 6. Scrub sensitive stack buffers
			addr_stack @a0, frame.subkey
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.blk0
			a1 = 64
			invoke ct.memzero
			addr_stack @a0, frame.ks0
			a1 = 64
			invoke ct.memzero

			rv = 1
		end
		ret
	end

// NaCl crypto_secretbox_xsalsa20poly1305 open (constant-time tag verify + wipe on fail)
align 4
secretbox_open:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, len_s @ abi.s1, ok @ abi.s2, n_s @ abi.s3
		if p_in == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.key]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.nonce]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.tag]
		if t0 == 0 then
			rv = 0
			ret
		end
		t0 = mem64[p_in + SecretboxParams.len]
		if t0 ~= 0 then
			t0 = mem64[p_in + SecretboxParams.src]
			if t0 == 0 then
				rv = 0
				ret
			end
			t0 = mem64[p_in + SecretboxParams.dst]
			if t0 == 0 then
				rv = 0
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(subkey: u8[32], blk0: u32[16], ks0: u8[64], calc_tag: u8[16], sp: SalsaStreamParams), align 16
			p := p_in
			len_s = mem64[p + SecretboxParams.len]

			// 1. subkey = HSalsa20(key, nonce[0..16])
			a0 = mem64[p + SecretboxParams.key]
			a1 = mem64[p + SecretboxParams.nonce]
			addr_stack @a2, frame.subkey
			invoke hsalsa20

			// 2. Generate block 0 keystream
			addr_stack @a1, frame.blk0
			movi @t0, 0x61707865
			mem32[a1 + 0] = t0:32
			movi @t0, 0x3320646e
			mem32[a1 + 20] = t0:32
			movi @t0, 0x79622d32
			mem32[a1 + 40] = t0:32
			movi @t0, 0x6b206574
			mem32[a1 + 60] = t0:32

			addr_stack @a0, frame.subkey
			t0 = mem32[a0 + 0]
			mem32[a1 + 4] = t0:32
			t0 = mem32[a0 + 4]
			mem32[a1 + 8] = t0:32
			t0 = mem32[a0 + 8]
			mem32[a1 + 12] = t0:32
			t0 = mem32[a0 + 12]
			mem32[a1 + 16] = t0:32
			t0 = mem32[a0 + 16]
			mem32[a1 + 44] = t0:32
			t0 = mem32[a0 + 20]
			mem32[a1 + 48] = t0:32
			t0 = mem32[a0 + 24]
			mem32[a1 + 52] = t0:32
			t0 = mem32[a0 + 28]
			mem32[a1 + 56] = t0:32

			a0 = mem64[p + SecretboxParams.nonce]
			t0 = mem32[a0 + 16]
			mem32[a1 + 24] = t0:32
			t0 = mem32[a0 + 20]
			mem32[a1 + 28] = t0:32
			t0 = 0
			mem64[a1 + 32] = t0

			addr_stack @a0, frame.blk0
			addr_stack @a1, frame.ks0
			a2 = 20
			invoke core

			// 3. Verify Poly1305 MAC over ciphertext src[0..len) BEFORE decrypting
			addr_stack @a0, frame.ks0
			a1 = mem64[p + SecretboxParams.src]
			a2 := len_s
			addr_stack @a3, frame.calc_tag
			invoke cc.mac

			a0 = mem64[p + SecretboxParams.tag]
			addr_stack @a1, frame.calc_tag
			a2 = 16
			invoke ct.eq
			ok := rv

			if ok == 0 then
				a0 = mem64[p + SecretboxParams.dst]
				a1 := len_s
				invoke ct.memzero
			else
				// 4. Decrypt first min(len, 32) bytes with ks0[32..64]
				n_s = 32
				if len_s <u n_s then
					n_s := len_s
				end
				a1 = mem64[p + SecretboxParams.src]
				a2 = mem64[p + SecretboxParams.dst]
				addr_stack @a3, frame.ks0
				a3 += 32
				t0 = 0
				while t0 <u n_s do
					t1 = mem8[a1 + t0]
					a0 = mem8[a3 + t0]
					t1 ^= a0
					mem8[a2 + t0] = t1
					t0 += 1
				end

				// 5. Decrypt remaining bytes starting at counter 1
				if len_s >u 32 then
					addr_stack @a0, frame.sp
					addr_stack @t0, frame.subkey
					mem64[a0 + SalsaStreamParams.key] = t0
					t0 = mem64[p + SecretboxParams.nonce]
					t0 += 16
					mem64[a0 + SalsaStreamParams.nonce] = t0
					t0 = mem64[p + SecretboxParams.src]
					t0 += 32
					mem64[a0 + SalsaStreamParams.src] = t0
					t0 = mem64[p + SecretboxParams.dst]
					t0 += 32
					mem64[a0 + SalsaStreamParams.dst] = t0
					t0 := len_s
					t0 -= 32
					mem64[a0 + SalsaStreamParams.len] = t0
					t0 = 1
					mem64[a0 + SalsaStreamParams.counter] = t0
					invoke stream_xor
				end
			end

			// 6. Scrub sensitive stack buffers
			addr_stack @a0, frame.subkey
			a1 = 32
			invoke ct.memzero
			addr_stack @a0, frame.blk0
			a1 = 64
			invoke ct.memzero
			addr_stack @a0, frame.ks0
			a1 = 64
			invoke ct.memzero
			addr_stack @a0, frame.calc_tag
			a1 = 16
			invoke ct.memzero

			rv := ok
		end
		ret
	end

end
