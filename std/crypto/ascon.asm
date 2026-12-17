// std/crypto/ascon.asm — Layer 1: NIST SP 800-232 Final Ascon-AEAD128, Ascon-Hash256 & Ascon-XOF128
// Specification: NIST SP 800-232 Final (August 2025) — little-endian byte order & final IVs:
//   Ascon-AEAD128 IV = 0x00001000808c0001 (v=1, a=12, b=8, tag=128b, rate=16B)
//   Ascon-Hash256 IV = 0x0000080100cc0002 (v=2, a=12, b=12, out=256b, rate=8B)
//   Ascon-XOF128  IV = 0x0000080000cc0003 (v=3, a=12, b=12, out=var, rate=8B)
// Dependencies: std/crypto/ct.asm (constant-time tag verification & state/plaintext zeroing)
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`), --no-simd, pin-safe.
// Regions: text

module_version 1, 0, 0

import "std/crypto/ct.asm" as ct

// ============================================================================
// Layer 0: Constants & Structs
// ============================================================================

KEY_SIZE      = 16
NONCE_SIZE    = 16
TAG_SIZE      = 16
AEAD_RATE     = 16
HASH_RATE     = 8
HASH256_SIZE  = 32

struct AsconAeadParams, layout=c
	key:     u64                // +0   *const u8 (16 bytes)
	nonce:   u64                // +8   *const u8 (16 bytes)
	aad:     u64                // +16  *const u8
	aad_len: u64                // +24  usize
	src:     u64                // +32  *const u8
	dst:     u64                // +40  *u8
	len:     u64                // +48  usize
	tag:     u64                // +56  *u8 (seal) or *const u8 (open), 16 bytes
end
assert AsconAeadParams.SIZE == 64
assert AsconAeadParams.key == 0
assert AsconAeadParams.nonce == 8
assert AsconAeadParams.aad == 16
assert AsconAeadParams.aad_len == 24
assert AsconAeadParams.src == 32
assert AsconAeadParams.dst == 40
assert AsconAeadParams.len == 48
assert AsconAeadParams.tag == 56

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _permute
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _aead_init_aad
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function aead128_seal(p: *const AsconAeadParams): bool
contract aead128_seal
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function aead128_open(p: *const AsconAeadParams): bool
contract aead128_open
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

contract _sponge_hash
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function hash256(data: *const u8, len: usize, out32: *u8)
contract hash256
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

// hydro: function xof128(data: *const u8, len: usize, out: *u8, out_len: usize)
contract xof128
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

align 16
_ascon_ivs:
	qword 0x00001000808c0001    // +0  IV_AEAD128 (NIST SP 800-232 Final)
	qword 0x0000080100cc0002    // +8  IV_HASH256 (NIST SP 800-232 Final)
	qword 0x0000080000cc0003    // +16 IV_XOF128  (NIST SP 800-232 Final)
	qword 0x8000000000000000    // +24 Domain separation bit (1 << 63)

	align 16
_ascon_rc:
	byte 0xf0, 0xe1, 0xd2, 0xc3, 0xb4, 0xa5, 0x96, 0x87
	byte 0x78, 0x69, 0x5a, 0x4b

	// _permute(arg0=u64[5]* state, arg1=start_round (0 for p^12, 4 for p^8))
	align 16
_permute:
	do
		let st_in @ abi.arg0, r_in @ abi.arg1
		let lane0 @ abi.s0, lane1 @ abi.s1, lane2 @ abi.s2, lane3 @ abi.s3, lane4 @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st_p: u64, rnd: u64, c0: u64, c1: u64, c2: u64, c3: u64), align 16
			mem64[stack + frame.st_p] = st_in
			mem64[stack + frame.rnd] = r_in

			lane0 = mem64[st_in + 0]
			lane1 = mem64[st_in + 8]
			lane2 = mem64[st_in + 16]
			lane3 = mem64[st_in + 24]
			lane4 = mem64[st_in + 32]

			a2 = mem64[stack + frame.rnd]
			while a2 <u 12 do
				// Add round constant
				addr.near @a0, _ascon_rc
				a1 = mem8[a0 + a2]
				lane2 ^= a1

				// Substitution layer (5-bit bitsliced S-box)
				lane0 ^= lane4
				lane4 ^= lane3
				lane2 ^= lane1

				a0 = -1
				a0 ^= lane0
				a0 &= lane1
				mem64[stack + frame.c0] = a0

				a1 = -1
				a1 ^= lane1
				a1 &= lane2
				mem64[stack + frame.c1] = a1

				a3 = -1
				a3 ^= lane2
				a3 &= lane3
				mem64[stack + frame.c2] = a3

				t0 = -1
				t0 ^= lane3
				t0 &= lane4
				mem64[stack + frame.c3] = t0

				t1 = -1
				t1 ^= lane4
				t1 &= lane0

				a1 = mem64[stack + frame.c1]
				lane0 ^= a1
				a3 = mem64[stack + frame.c2]
				lane1 ^= a3
				t0 = mem64[stack + frame.c3]
				lane2 ^= t0
				lane3 ^= t1
				a0 = mem64[stack + frame.c0]
				lane4 ^= a0

				lane1 ^= lane0
				lane0 ^= lane4
				lane3 ^= lane2
				t0 = -1
				lane2 ^= t0

				// Linear diffusion layer
				t0 = ror64(lane0, 19)
				t1 = ror64(lane0, 28)
				lane0 ^= t0
				lane0 ^= t1

				t0 = ror64(lane1, 61)
				t1 = ror64(lane1, 39)
				lane1 ^= t0
				lane1 ^= t1

				t0 = ror64(lane2, 1)
				t1 = ror64(lane2, 6)
				lane2 ^= t0
				lane2 ^= t1

				t0 = ror64(lane3, 10)
				t1 = ror64(lane3, 17)
				lane3 ^= t0
				lane3 ^= t1

				t0 = ror64(lane4, 7)
				t1 = ror64(lane4, 41)
				lane4 ^= t0
				lane4 ^= t1

				a2 += 1
			end

			a0 = mem64[stack + frame.st_p]
			mem64[a0 + 0] = lane0
			mem64[a0 + 8] = lane1
			mem64[a0 + 16] = lane2
			mem64[a0 + 24] = lane3
			mem64[a0 + 32] = lane4
		end
		ret
	end

// _aead_init_aad(arg0=u64[5]* state, arg1=const AsconAeadParams* p)
// Initializes Ascon-AEAD128 state, absorbs AAD (if non-empty), and applies domain separation.
align 16
_aead_init_aad:
	do
		let st_in @ abi.arg0, p_in @ abi.arg1
		let st @ abi.s0, ap @ abi.s1, aad_p @ abi.s2, rem @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st := st_in
			ap := p_in

			// S[0] = IV_AEAD128, S[1..2] = K0..K1, S[3..4] = N0..N1
			addr.near @a0, _ascon_ivs
			t0 = mem64[a0 + 0]
			mem64[st + 0] = t0

			a0 = mem64[ap + AsconAeadParams.key]
			t0 = mem64[a0 + 0]
			t1 = mem64[a0 + 8]
			mem64[st + 8] = t0
			mem64[st + 16] = t1

			a0 = mem64[ap + AsconAeadParams.nonce]
			t0 = mem64[a0 + 0]
			t1 = mem64[a0 + 8]
			mem64[st + 24] = t0
			mem64[st + 32] = t1

			// p^12(S)
			a0 := st
			a1 = 0
			invoke _permute

			// S[3] ^= K0, S[4] ^= K1
			a0 = mem64[ap + AsconAeadParams.key]
			t0 = mem64[a0 + 0]
			t1 = mem64[st + 24]
			t1 ^= t0
			mem64[st + 24] = t1

			t0 = mem64[a0 + 8]
			t1 = mem64[st + 32]
			t1 ^= t0
			mem64[st + 32] = t1

			// Process AAD if aad_len > 0
			rem = mem64[ap + AsconAeadParams.aad_len]
			if rem ~= 0 then
				aad_p = mem64[ap + AsconAeadParams.aad]
				while rem >=u AEAD_RATE do
					t0 = mem64[aad_p + 0]
					t1 = mem64[st + 0]
					t1 ^= t0
					mem64[st + 0] = t1

					t0 = mem64[aad_p + 8]
					t1 = mem64[st + 8]
					t1 ^= t0
					mem64[st + 8] = t1

					a0 := st
					a1 = 4
					invoke _permute

					aad_p += AEAD_RATE
					rem -= AEAD_RATE
				end

				// Final partial AAD block + 0x01 padding
				a0 = 0
				while a0 <u rem do
					t0 = mem8[aad_p + a0]
					t1 = mem8[st + a0]
					t1 ^= t0
					mem8[st + a0] = t1
					a0 += 1
				end
				t1 = mem8[st + rem]
				t1 ^= 0x01
				mem8[st + rem] = t1

				a0 := st
				a1 = 4
				invoke _permute
			end

			// Domain separation: S[4] ^= (1 << 63)
			addr.near @a0, _ascon_ivs
			t0 = mem64[a0 + 24]
			t1 = mem64[st + 32]
			t1 ^= t0
			mem64[st + 32] = t1
		end
		ret
	end

// aead128_seal(arg0=const AsconAeadParams* p): bool
align 16
aead128_seal:
	do
		let p_in @ abi.arg0
		let ap @ abi.s0, st_p @ abi.s1, src_p @ abi.s2, dst_p @ abi.s3, rem @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.key]
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.nonce]
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.tag]
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.aad_len]
		if t0 ~= 0 then
			t1 = mem64[p_in + AsconAeadParams.aad]
			if t1 == 0 then
				res = 0
				ret
			end
		end
		t0 = mem64[p_in + AsconAeadParams.len]
		if t0 ~= 0 then
			t1 = mem64[p_in + AsconAeadParams.src]
			if t1 == 0 then
				res = 0
				ret
			end
			t1 = mem64[p_in + AsconAeadParams.dst]
			if t1 == 0 then
				res = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u64[5]), align 16
			ap := p_in
			addr_stack @st_p, frame.st

			a0 := st_p
			a1 := ap
			invoke _aead_init_aad

			// Encrypt full 16-byte blocks
			src_p = mem64[ap + AsconAeadParams.src]
			dst_p = mem64[ap + AsconAeadParams.dst]
			rem = mem64[ap + AsconAeadParams.len]
			while rem >=u AEAD_RATE do
				t0 = mem64[src_p + 0]
				t1 = mem64[st_p + 0]
				t1 ^= t0
				mem64[st_p + 0] = t1
				mem64[dst_p + 0] = t1

				t0 = mem64[src_p + 8]
				t1 = mem64[st_p + 8]
				t1 ^= t0
				mem64[st_p + 8] = t1
				mem64[dst_p + 8] = t1

				a0 := st_p
				a1 = 4
				invoke _permute

				src_p += AEAD_RATE
				dst_p += AEAD_RATE
				rem -= AEAD_RATE
			end

			// Final partial plaintext block + 0x01 padding
			a0 = 0
			while a0 <u rem do
				t0 = mem8[src_p + a0]
				t1 = mem8[st_p + a0]
				t1 ^= t0
				mem8[st_p + a0] = t1
				mem8[dst_p + a0] = t1
				a0 += 1
			end
			t1 = mem8[st_p + rem]
			t1 ^= 0x01
			mem8[st_p + rem] = t1

			// Finalization: S[2] ^= K0, S[3] ^= K1, p^12(S), T = (S[3]^K0, S[4]^K1)
			a0 = mem64[ap + AsconAeadParams.key]
			t0 = mem64[a0 + 0]
			t1 = mem64[st_p + 16]
			t1 ^= t0
			mem64[st_p + 16] = t1

			t0 = mem64[a0 + 8]
			t1 = mem64[st_p + 24]
			t1 ^= t0
			mem64[st_p + 24] = t1

			a0 := st_p
			a1 = 0
			invoke _permute

			a0 = mem64[ap + AsconAeadParams.key]
			a1 = mem64[ap + AsconAeadParams.tag]
			t0 = mem64[st_p + 24]
			t1 = mem64[a0 + 0]
			t0 ^= t1
			mem64[a1 + 0] = t0

			t0 = mem64[st_p + 32]
			t1 = mem64[a0 + 8]
			t0 ^= t1
			mem64[a1 + 8] = t0

			// Zero secret state on stack
			a0 := st_p
			a1 = 40
			invoke ct.memzero
			res = 1
		end
		ret
	end

// aead128_open(arg0=const AsconAeadParams* p): bool
align 16
aead128_open:
	do
		let p_in @ abi.arg0
		let ap @ abi.s0, st_p @ abi.s1, src_p @ abi.s2, dst_p @ abi.s3, rem @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.key]
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.nonce]
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.tag]
		if t0 == 0 then
			res = 0
			ret
		end
		t0 = mem64[p_in + AsconAeadParams.aad_len]
		if t0 ~= 0 then
			t1 = mem64[p_in + AsconAeadParams.aad]
			if t1 == 0 then
				res = 0
				ret
			end
		end
		t0 = mem64[p_in + AsconAeadParams.len]
		if t0 ~= 0 then
			t1 = mem64[p_in + AsconAeadParams.src]
			if t1 == 0 then
				res = 0
				ret
			end
			t1 = mem64[p_in + AsconAeadParams.dst]
			if t1 == 0 then
				res = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u64[5], ctag: u8[16]), align 16
			ap := p_in
			addr_stack @st_p, frame.st

			a0 := st_p
			a1 := ap
			invoke _aead_init_aad

			// Decrypt full 16-byte blocks
			src_p = mem64[ap + AsconAeadParams.src]
			dst_p = mem64[ap + AsconAeadParams.dst]
			rem = mem64[ap + AsconAeadParams.len]
			while rem >=u AEAD_RATE do
				t0 = mem64[src_p + 0]
				t1 = mem64[st_p + 0]
				t1 ^= t0
				mem64[dst_p + 0] = t1
				mem64[st_p + 0] = t0

				t0 = mem64[src_p + 8]
				t1 = mem64[st_p + 8]
				t1 ^= t0
				mem64[dst_p + 8] = t1
				mem64[st_p + 8] = t0

				a0 := st_p
				a1 = 4
				invoke _permute

				src_p += AEAD_RATE
				dst_p += AEAD_RATE
				rem -= AEAD_RATE
			end

			// Final partial ciphertext block + 0x01 padding
			a0 = 0
			while a0 <u rem do
				t0 = mem8[src_p + a0]
				t1 = mem8[st_p + a0]
				t1 ^= t0
				mem8[dst_p + a0] = t1
				mem8[st_p + a0] = t0
				a0 += 1
			end
			t1 = mem8[st_p + rem]
			t1 ^= 0x01
			mem8[st_p + rem] = t1

			// Finalization: S[2] ^= K0, S[3] ^= K1, p^12(S), computed_tag = (S[3]^K0, S[4]^K1)
			a0 = mem64[ap + AsconAeadParams.key]
			t0 = mem64[a0 + 0]
			t1 = mem64[st_p + 16]
			t1 ^= t0
			mem64[st_p + 16] = t1

			t0 = mem64[a0 + 8]
			t1 = mem64[st_p + 24]
			t1 ^= t0
			mem64[st_p + 24] = t1

			a0 := st_p
			a1 = 0
			invoke _permute

			addr_stack @src_p, frame.ctag
			a0 = mem64[ap + AsconAeadParams.key]
			t0 = mem64[st_p + 24]
			t1 = mem64[a0 + 0]
			t0 ^= t1
			mem64[src_p + 0] = t0

			t0 = mem64[st_p + 32]
			t1 = mem64[a0 + 8]
			t0 ^= t1
			mem64[src_p + 8] = t0

			// Constant-time tag comparison
			a0 := src_p
			a1 = mem64[ap + AsconAeadParams.tag]
			a2 = TAG_SIZE
			invoke ct.eq
			rem := res

			// Zero secret state & computed tag on stack
			a0 := st_p
			a1 = 40
			invoke ct.memzero
			a0 := src_p
			a1 = TAG_SIZE
			invoke ct.memzero

			if rem == 0 then
				a0 = mem64[ap + AsconAeadParams.dst]
				a1 = mem64[ap + AsconAeadParams.len]
				invoke ct.memzero
				res = 0
			else
				res = 1
			end
		end
		ret
	end

// _sponge_hash(arg0=data, arg1=len, arg2=out, arg3=packed(out_len | (is_xof << 63)))
align 16
_sponge_hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, spec_in @ abi.arg3
		let st_p @ abi.s0, dp @ abi.s1, rem @ abi.s2, op @ abi.s3, orem @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1

		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u64[5]), align 16
			dp := data_in
			rem := len_in
			op := out_in
			addr_stack @st_p, frame.st

			// Select IV (bit 63 of spec_in: 0 = Hash256, 1 = XOF128)
			addr.near @a0, _ascon_ivs
			t0 := spec_in
			t0 >>= 63
			if t0 ~= 0 then
				t1 = mem64[a0 + 16]
			else
				t1 = mem64[a0 + 8]
			end
			orem := spec_in
			orem <<= 1
			orem >>= 1

			mem64[st_p + 0] = t1
			t0 = 0
			mem64[st_p + 8] = t0
			mem64[st_p + 16] = t0
			mem64[st_p + 24] = t0
			mem64[st_p + 32] = t0

			// Initial p^12(S)
			a0 := st_p
			a1 = 0
			invoke _permute

			// Absorb full 8-byte blocks
			if dp ~= 0 then
				while rem >=u HASH_RATE do
					t0 = mem64[dp + 0]
					t1 = mem64[st_p + 0]
					t1 ^= t0
					mem64[st_p + 0] = t1

					a0 := st_p
					a1 = 0
					invoke _permute

					dp += HASH_RATE
					rem -= HASH_RATE
				end

				// Final partial block
				a0 = 0
				while a0 <u rem do
					t0 = mem8[dp + a0]
					t1 = mem8[st_p + a0]
					t1 ^= t0
					mem8[st_p + a0] = t1
					a0 += 1
				end
			else
				rem = 0
			end

			// 0x01 padding + final absorption p^12(S)
			t1 = mem8[st_p + rem]
			t1 ^= 0x01
			mem8[st_p + rem] = t1

			a0 := st_p
			a1 = 0
			invoke _permute

			// Squeeze orem bytes (8 bytes per p^12)
			while orem >=u HASH_RATE do
				t0 = mem64[st_p + 0]
				mem64[op + 0] = t0
				op += HASH_RATE
				orem -= HASH_RATE
				if orem ~= 0 then
					a0 := st_p
					a1 = 0
					invoke _permute
				end
			end

			a0 = 0
			while a0 <u orem do
				t0 = mem8[st_p + a0]
				mem8[op + a0] = t0
				a0 += 1
			end
		end
		ret
	end

// hash256(arg0=const u8* data, arg1=usize len, arg2=u8* out32)
align 16
hash256:
	do
		let spec @ abi.arg3
		frame save abi.lr, align 16
			spec = HASH256_SIZE
			invoke _sponge_hash
		end
		ret
	end

// xof128(arg0=const u8* data, arg1=usize len, arg2=u8* out, arg3=usize out_len)
align 16
xof128:
	do
		let spec @ abi.arg3, t0 @ abi.t0
		frame save abi.lr, align 16
			addr.near @t0, _ascon_ivs
			t0 = mem64[t0 + 24]
			spec |= t0
			invoke _sponge_hash
		end
		ret
	end

end
