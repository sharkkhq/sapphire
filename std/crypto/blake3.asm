// std/crypto/blake3.asm — Layer 1: Dual-Arch Official BLAKE3 Merkle-Tree Cryptographic Hash & XOF
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Full BLAKE3 specification: arbitrary streaming input sizes (0..2^64 bytes via 54-entry CV stack),
// Merkle-tree parent merging, and arbitrary-length XOF output.
// Supports both x86-64 (--target sysv_x64) and AArch64 (--target aapcs64 / darwin_a64).
// All routines are contract-verified by sapphire check --contracts.

module_version 1, 0, 0

// ============================================================================
// Layer 0: Shared BLAKE3 Constants & Context Struct (dual-arch)
// ============================================================================
DIGEST_SIZE   = 32
BLOCK_SIZE = 64
CHUNK_SIZE = 1024

B3_CHUNK_START         = 1
B3_CHUNK_END           = 2
B3_PARENT              = 4
B3_ROOT                = 8
B3_KEYED_HASH          = 16
B3_DERIVE_KEY_CONTEXT  = 32
B3_DERIVE_KEY_MATERIAL = 64

struct Blake3Ctx
	cv:         u32[8]          // +0..31     current chunk chaining value
	chunk_ctr:  u64             // +32..39    current chunk counter (0, 1, ...)
	buf:        u8[64]          // +40..103   partial 64-byte block buffer
	buf_len:    u8              // +104       bytes in buf (0..64)
	blocks_c:   u8              // +105       blocks compressed in current chunk (0..16)
	cv_stack_n: u8              // +106       number of 32B CVs on cv_stack (0..54)
	flags:      u8              // +107       domain flags
	key:        u32[8]          // +108..139  IV (or 32B key)
	cv_stack:   u32[432]        // +140..1867 54 x 32B Merkle tree CV stack
	pad0:       u32             // +1868..1871
end
assert Blake3Ctx.SIZE == 1872

struct _CompressMeta, layout=c
	ctr:     u64                // +0   counter64
	blk_len: u32                // +8   block length (0..64)
	flags:   u32                // +12  domain flags
end
assert _CompressMeta.SIZE == 16

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract _blake3_g
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract compress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
	stack_net 0
end

// hydro: function init(ctx: *Blake3Ctx)
contract init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_keyed(ctx: *Blake3Ctx, key32: *const u8)
contract init_keyed
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_derive_key(ctx: *Blake3Ctx, context_ptr: *const u8, context_len: usize)
contract init_derive_key
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 704
	stack_net 0
end

// hydro: function update(ctx: *Blake3Ctx, data: *const u8, len: usize)
contract update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 576
	stack_net 0
end

// hydro: function finish(ctx: *Blake3Ctx, out: *u8, out_len: usize)
contract finish
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 608
	stack_net 0
end

// hydro: function hash(data: *const u8, len: usize, out: *u8, out_len: usize)
contract hash
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 2592
	stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
b3_iv:
	dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
	dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

	// Pre-expanded BLAKE3 message schedule across all 7 rounds (7 x 16 = 112 bytes)
	align 16
b3_sched:
	byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
	byte  2,  6,  3, 10,  7,  0,  4, 13,  1, 11, 12,  5,  9, 14, 15,  8
	byte  3,  4, 10, 12, 13,  2,  7, 14,  6,  5,  9,  0, 11, 15,  8,  1
	byte 10,  7, 12,  9, 14,  3, 13, 15,  4,  0, 11,  2,  5,  8,  1,  6
	byte 12, 13,  9, 11, 15, 10, 14,  8,  7,  2,  5,  3,  0,  1,  6,  4
	byte  9, 14, 11,  5,  8, 12, 15,  1, 13,  3,  0, 10,  2,  6,  4,  7
	byte 11, 15,  5,  0,  1,  9,  8,  6, 14, 10,  2, 12,  3,  4,  7, 13

	align 16
b3_g_idx:
	byte 0, 4, 8, 12,  1, 5, 9, 13,  2, 6, 10, 14,  3, 7, 11, 15
	byte 0, 5, 10, 15, 1, 6, 11, 12, 2, 7, 8, 13,   3, 4, 9, 14

	// _blake3_g(arg0=u32[16]* v, arg1=packed_abcd, arg2=mx, arg3=my)
	// Rotations (16, 12, 8, 7) on 32-bit words.
	align 16
_blake3_g:
	do
		let vp @ abi.arg0, abcd @ abi.arg1, xv @ abi.arg2, yv @ abi.arg3
		let dv @ abi.arg1, ac @ abi.t0, bv @ abi.t1
		let pa @ abi.s0, pb @ abi.s1, pc @ abi.s2, pd @ abi.s3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			pa = abcd
			pa &= 0xFF
			pa <<= 2
			pa += vp
			abcd >>= 8
			pb = abcd
			pb &= 0xFF
			pb <<= 2
			pb += vp
			abcd >>= 8
			pc = abcd
			pc &= 0xFF
			pc <<= 2
			pc += vp
			abcd >>= 8
			pd = abcd
			pd &= 0xFF
			pd <<= 2
			pd += vp

			ac = mem32[pa]
			bv = mem32[pb]
			ac += bv
			ac += xv
			mem32[pa] = ac

			dv = mem32[pd]
			dv ~= ac
			if_arch aarch64
				ror @dv:32, @dv:32, 16
			elseif_arch x86
				ror @dv:32, 16
			end

			ac = mem32[pc]
			ac += dv
			mem32[pc] = ac

			bv ~= ac
			if_arch aarch64
				ror @bv:32, @bv:32, 12
			elseif_arch x86
				ror @bv:32, 12
			end

			ac = mem32[pa]
			ac += bv
			ac += yv
			mem32[pa] = ac

			dv ~= ac
			if_arch aarch64
				ror @dv:32, @dv:32, 8
			elseif_arch x86
				ror @dv:32, 8
			end
			mem32[pd] = dv

			ac = mem32[pc]
			ac += dv
			mem32[pc] = ac

			bv ~= ac
			if_arch aarch64
				ror @bv:32, @bv:32, 7
			elseif_arch x86
				ror @bv:32, 7
			end
			mem32[pb] = bv
		end
		ret
	end

// compress(arg0=u32[8]* cv, arg1=u8[64]* blk, arg2=u32[16]* out16, arg3=const _CompressMeta*)
align 16
compress:
	do
		let cv_in @ abi.arg0, blk_in @ abi.arg1, out_in @ abi.arg2, meta_in @ abi.arg3
		let va @ abi.arg0, vb @ abi.arg1, vc @ abi.arg2, vd @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let mp @ abi.s0, vp @ abi.s1, rnd @ abi.s2, sp_sch @ abi.s3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(v: u32[16], cv_p: u64, out_p: u64), align 16
			mem64[stack + frame.cv_p] = cv_in
			mem64[stack + frame.out_p] = out_in
			mp = blk_in
			addr_stack @vp, frame.v

			// v[0..7] = cv[0..7], v[8..11] = IV[0..3]
			t0 = mem64[cv_in + 0]
			mem64[vp + 0] = t0
			t0 = mem64[cv_in + 8]
			mem64[vp + 8] = t0
			t0 = mem64[cv_in + 16]
			mem64[vp + 16] = t0
			t0 = mem64[cv_in + 24]
			mem64[vp + 24] = t0

			addr.near @t0, b3_iv
			t1 = mem64[t0 + 0]
			mem64[vp + 32] = t1
			t1 = mem64[t0 + 8]
			mem64[vp + 40] = t1

			// v[12] = lo32(counter), v[13] = hi32(counter), v[14] = blk_len, v[15] = flags
			t0 = mem64[meta_in + _CompressMeta.ctr]
			mem64[vp + 48] = t0
			t0 = mem32[meta_in + _CompressMeta.blk_len]
			mem32[vp + 56] = t0
			t0 = mem32[meta_in + _CompressMeta.flags]
			mem32[vp + 60] = t0

			// 7 rounds of 8 inlined quarter-rounds (va, vb, vc, vd live in registers)
			addr.near @sp_sch, b3_sched
			rnd = 0
			while rnd <u 7 do
				// Col 0: G(0, 4, 8, 12, s[0], s[1])
				va = mem32[vp + 0]
				vb = mem32[vp + 16]
				vc = mem32[vp + 32]
				vd = mem32[vp + 48]
				t0 = mem8[sp_sch + 0]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 1]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 0] = va
				mem32[vp + 16] = vb
				mem32[vp + 32] = vc
				mem32[vp + 48] = vd

				// Col 1: G(1, 5, 9, 13, s[2], s[3])
				va = mem32[vp + 4]
				vb = mem32[vp + 20]
				vc = mem32[vp + 36]
				vd = mem32[vp + 52]
				t0 = mem8[sp_sch + 2]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 3]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 4] = va
				mem32[vp + 20] = vb
				mem32[vp + 36] = vc
				mem32[vp + 52] = vd

				// Col 2: G(2, 6, 10, 14, s[4], s[5])
				va = mem32[vp + 8]
				vb = mem32[vp + 24]
				vc = mem32[vp + 40]
				vd = mem32[vp + 56]
				t0 = mem8[sp_sch + 4]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 5]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 8] = va
				mem32[vp + 24] = vb
				mem32[vp + 40] = vc
				mem32[vp + 56] = vd

				// Col 3: G(3, 7, 11, 15, s[6], s[7]) — keep v[15] live in vd for Diag 0
				va = mem32[vp + 12]
				vb = mem32[vp + 28]
				vc = mem32[vp + 44]
				vd = mem32[vp + 60]
				t0 = mem8[sp_sch + 6]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 7]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 12] = va
				mem32[vp + 28] = vb
				mem32[vp + 44] = vc

				// Diag 0: G(0, 5, 10, 15, s[8], s[9]) — vd already holds v[15]
				va = mem32[vp + 0]
				vb = mem32[vp + 20]
				vc = mem32[vp + 40]
				t0 = mem8[sp_sch + 8]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 9]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 0] = va
				mem32[vp + 20] = vb
				mem32[vp + 40] = vc
				mem32[vp + 60] = vd

				// Diag 1: G(1, 6, 11, 12, s[10], s[11])
				va = mem32[vp + 4]
				vb = mem32[vp + 24]
				vc = mem32[vp + 44]
				vd = mem32[vp + 48]
				t0 = mem8[sp_sch + 10]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 11]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 4] = va
				mem32[vp + 24] = vb
				mem32[vp + 44] = vc
				mem32[vp + 48] = vd

				// Diag 2: G(2, 7, 8, 13, s[12], s[13])
				va = mem32[vp + 8]
				vb = mem32[vp + 28]
				vc = mem32[vp + 32]
				vd = mem32[vp + 52]
				t0 = mem8[sp_sch + 12]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 13]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 8] = va
				mem32[vp + 28] = vb
				mem32[vp + 32] = vc
				mem32[vp + 52] = vd

				// Diag 3: G(3, 4, 9, 14, s[14], s[15])
				va = mem32[vp + 12]
				vb = mem32[vp + 16]
				vc = mem32[vp + 36]
				vd = mem32[vp + 56]
				t0 = mem8[sp_sch + 14]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 16
				elseif_arch x86
					ror @vd:32, 16
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 12
				elseif_arch x86
					ror @vb:32, 12
				end
				t0 = mem8[sp_sch + 15]
				t1 = mem32[mp + t0 * 4]
				va += vb
				va += t1
				vd ~= va
				if_arch aarch64
					ror @vd:32, @vd:32, 8
				elseif_arch x86
					ror @vd:32, 8
				end
				vc += vd
				vb ~= vc
				if_arch aarch64
					ror @vb:32, @vb:32, 7
				elseif_arch x86
					ror @vb:32, 7
				end
				mem32[vp + 12] = va
				mem32[vp + 16] = vb
				mem32[vp + 36] = vc
				mem32[vp + 56] = vd

				sp_sch += 16
				rnd += 1
			end

			// Output 16 u32s: out[i] = v[i] ^ v[i+8], out[i+8] = v[i+8] ^ cv[i]
			va = mem64[stack + frame.cv_p]
			vb = mem64[stack + frame.out_p]

			t0 = mem64[vp + 0]
			t1 = mem64[vp + 32]
			t0 ~= t1
			mem64[vb + 0] = t0
			t0 = mem64[va + 0]
			t1 ~= t0
			mem64[vb + 32] = t1

			t0 = mem64[vp + 8]
			t1 = mem64[vp + 40]
			t0 ~= t1
			mem64[vb + 8] = t0
			t0 = mem64[va + 8]
			t1 ~= t0
			mem64[vb + 40] = t1

			t0 = mem64[vp + 16]
			t1 = mem64[vp + 48]
			t0 ~= t1
			mem64[vb + 16] = t0
			t0 = mem64[va + 16]
			t1 ~= t0
			mem64[vb + 48] = t1

			t0 = mem64[vp + 24]
			t1 = mem64[vp + 56]
			t0 ~= t1
			mem64[vb + 24] = t0
			t0 = mem64[va + 24]
			t1 ~= t0
			mem64[vb + 56] = t1
		end
		ret
	end

// init(arg0=Blake3Ctx*)
align 16
init:
	do
		let ctx @ abi.arg0, iv_p @ abi.arg1, key_p @ abi.arg2, tmp @ abi.t0
		addr.near @iv_p, b3_iv
		key_p = ctx
		key_p += Blake3Ctx.key
		tmp = mem64[iv_p + 0]
		mem64[ctx + 0] = tmp
		mem64[key_p + 0] = tmp
		tmp = mem64[iv_p + 8]
		mem64[ctx + 8] = tmp
		mem64[key_p + 8] = tmp
		tmp = mem64[iv_p + 16]
		mem64[ctx + 16] = tmp
		mem64[key_p + 16] = tmp
		tmp = mem64[iv_p + 24]
		mem64[ctx + 24] = tmp
		mem64[key_p + 24] = tmp
		tmp = 0
		mem64[ctx + Blake3Ctx.chunk_ctr] = tmp
		mem32[ctx + Blake3Ctx.buf_len] = tmp    // clears buf_len, blocks_c, cv_stack_n, flags
		ret
	end

// init_keyed(arg0=Blake3Ctx*, arg1=const u8[32]* key32)
align 16
init_keyed:
	do
		let ctx @ abi.arg0, key_p @ abi.arg1, dst_k @ abi.arg2, idx @ abi.arg3, tmp @ abi.t0
		if ctx == 0 then
			ret
		end
		if key_p == 0 then
			ret
		end
		dst_k = ctx
		dst_k += Blake3Ctx.key
		idx = 0
		while idx <u 8 do
			tmp = mem32[key_p + idx * 4]
			mem32[ctx + idx * 4] = tmp
			mem32[dst_k + idx * 4] = tmp
			idx += 1
		end
		tmp = 0
		mem64[ctx + Blake3Ctx.chunk_ctr] = tmp
		mem32[ctx + Blake3Ctx.buf_len] = tmp
		tmp = B3_KEYED_HASH
		mem8[ctx + Blake3Ctx.flags] = tmp
		ret
	end

// init_derive_key(arg0=Blake3Ctx*, arg1=const u8* context_ptr, arg2=usize context_len)
align 16
init_derive_key:
	do
		let ctx_in @ abi.arg0, cptr_in @ abi.arg1, clen_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cptr @ abi.s1, clen @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx_key: u8[32]), align 16
			if ctx_in == 0 then
				goto .dk_ret
			end
			ctx = ctx_in
			cptr = cptr_in
			clen = clen_in
			if cptr == 0 then
				clen = 0
			end

			// Step 1: Hash context string with IV and B3_DERIVE_KEY_CONTEXT flag -> 32-byte ctx_key
			a0 = ctx
			invoke init
			t0 = B3_DERIVE_KEY_CONTEXT
			mem8[ctx + Blake3Ctx.flags] = t0
			a0 = ctx
			a1 = cptr
			a2 = clen
			invoke update
			a0 = ctx
			addr_stack @a1, frame.ctx_key
			a2 = 32
			invoke finish

			// Step 2: Load ctx_key as 8 LE u32 words into ctx.cv and ctx.key, reset state, set B3_DERIVE_KEY_MATERIAL
			addr_stack @a0, frame.ctx_key
			a1 = ctx
			a1 += Blake3Ctx.key
			t0 = 0
			while t0 <u 8 do
				t1 = mem32[a0 + t0 * 4]
				mem32[ctx + t0 * 4] = t1
				mem32[a1 + t0 * 4] = t1
				t0 += 1
			end
			t0 = 0
			mem64[ctx + Blake3Ctx.chunk_ctr] = t0
			mem32[ctx + Blake3Ctx.buf_len] = t0
			t0 = B3_DERIVE_KEY_MATERIAL
			mem8[ctx + Blake3Ctx.flags] = t0
			.dk_ret:
		end
		ret
	end

// update(arg0=Blake3Ctx*, arg1=const u8* data, arg2=len)
align 16
update:
	do
		let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, dp @ abi.s1, rem @ abi.s2
		let cctr @ abi.s3, stk_p @ abi.s4

		if len_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out16: u32[16], pblk: u8[64], new_cv: u32[8], cmeta: _CompressMeta), align 16
			ctx = ctx_in
			dp = data_in
			rem = len_in

			while rem ~= 0 do
				t0 = mem8[ctx + Blake3Ctx.blocks_c]
				t1 = mem8[ctx + Blake3Ctx.buf_len]

				// Fast path: buf empty and > 64 bytes remain — compress full blocks directly from dp
				if t1 == 0 then
					if rem >u 64 then
						if t0 <u 15 then
							a2 = mem8[ctx + Blake3Ctx.flags]
							if t0 == 0 then
								a2 |= B3_CHUNK_START
							end
							t0 = mem64[ctx + Blake3Ctx.chunk_ctr]
							mem64[stack + frame.cmeta + _CompressMeta.ctr] = t0
							t0 = 64
							mem32[stack + frame.cmeta + _CompressMeta.blk_len] = t0
							mem32[stack + frame.cmeta + _CompressMeta.flags] = a2
							a0 = ctx
							a1 = dp
							addr_stack @a2, frame.out16
							addr_stack @a3, frame.cmeta
							invoke compress

							addr_stack @a0, frame.out16
							t0 = mem64[a0 + 0]
							mem64[ctx + 0] = t0
							t0 = mem64[a0 + 8]
							mem64[ctx + 8] = t0
							t0 = mem64[a0 + 16]
							mem64[ctx + 16] = t0
							t0 = mem64[a0 + 24]
							mem64[ctx + 24] = t0

							t0 = mem8[ctx + Blake3Ctx.blocks_c]
							t0 += 1
							mem8[ctx + Blake3Ctx.blocks_c] = t0
							dp += 64
							rem -= 64
							continue
						end
						// blocks_c == 15, buf empty, rem > 64: finalize chunk directly from dp
						a1 = dp
						dp += 64
						rem -= 64
						goto .finalize_chunk
					end
				end

				// If current block buf is full (64 bytes), compress or finalize chunk
				if t1 == 64 then
					if t0 == 15 then
						a1 = ctx
						a1 += Blake3Ctx.buf
						goto .finalize_chunk
					end
					a2 = mem8[ctx + Blake3Ctx.flags]
					if t0 == 0 then
						a2 |= B3_CHUNK_START
					end
					t0 = mem64[ctx + Blake3Ctx.chunk_ctr]
					mem64[stack + frame.cmeta + _CompressMeta.ctr] = t0
					t0 = 64
					mem32[stack + frame.cmeta + _CompressMeta.blk_len] = t0
					mem32[stack + frame.cmeta + _CompressMeta.flags] = a2
					a0 = ctx
					a1 = ctx
					a1 += Blake3Ctx.buf
					addr_stack @a2, frame.out16
					addr_stack @a3, frame.cmeta
					invoke compress

					addr_stack @a0, frame.out16
					t0 = mem64[a0 + 0]
					mem64[ctx + 0] = t0
					t0 = mem64[a0 + 8]
					mem64[ctx + 8] = t0
					t0 = mem64[a0 + 16]
					mem64[ctx + 16] = t0
					t0 = mem64[a0 + 24]
					mem64[ctx + 24] = t0

					t0 = mem8[ctx + Blake3Ctx.blocks_c]
					t0 += 1
					mem8[ctx + Blake3Ctx.blocks_c] = t0
					t0 = 0
					mem8[ctx + Blake3Ctx.buf_len] = t0
					continue
				end

				// Fill buf with min(rem, 64 - buf_len) bytes
				a0 = t1
				a1 = 64
				a1 -= a0
				if a1 >u rem then
					a1 = rem
				end
				a2 = ctx
				a2 += Blake3Ctx.buf
				a2 += a0
				t0 = 0
				while t0 <u a1 do
					t1 = mem8[dp + t0]
					mem8[a2 + t0] = t1
					t0 += 1
				end
				a0 += a1
				mem8[ctx + Blake3Ctx.buf_len] = a0
				dp += a1
				rem -= a1
				continue

				.finalize_chunk:
				// Finalize 16th block (a1 = block ptr) & merge into cv_stack
				t0 = mem64[ctx + Blake3Ctx.chunk_ctr]
				mem64[stack + frame.cmeta + _CompressMeta.ctr] = t0
				t0 = 64
				mem32[stack + frame.cmeta + _CompressMeta.blk_len] = t0
				t0 = mem8[ctx + Blake3Ctx.flags]
				t0 |= B3_CHUNK_END
				mem32[stack + frame.cmeta + _CompressMeta.flags] = t0
				a0 = ctx
				addr_stack @a2, frame.out16
				addr_stack @a3, frame.cmeta
				invoke compress

				// Copy out16[0..7] -> new_cv[0..7]
				addr_stack @a0, frame.out16
				addr_stack @a1, frame.new_cv
				t0 = mem64[a0 + 0]
				mem64[a1 + 0] = t0
				t0 = mem64[a0 + 8]
				mem64[a1 + 8] = t0
				t0 = mem64[a0 + 16]
				mem64[a1 + 16] = t0
				t0 = mem64[a0 + 24]
				mem64[a1 + 24] = t0

				// Increment chunk_ctr (total_chunks = chunk_ctr + 1), merge while (total_chunks & 1) == 0
				cctr = mem64[ctx + Blake3Ctx.chunk_ctr]
				cctr += 1
				mem64[ctx + Blake3Ctx.chunk_ctr] = cctr
				while cctr == cctr do
					t0 = cctr
					t0 &= 1
					if t0 ~= 0 then
						break
					end
					// Pop top CV from cv_stack into pblk[0..31], new_cv into pblk[32..63]
					t0 = mem8[ctx + Blake3Ctx.cv_stack_n]
					t0 -= 1
					mem8[ctx + Blake3Ctx.cv_stack_n] = t0
					t0 <<= 5
					stk_p = ctx
					stk_p += Blake3Ctx.cv_stack
					stk_p += t0
					addr_stack @a0, frame.pblk
					addr_stack @a1, frame.new_cv
					t0 = mem64[stk_p + 0]
					mem64[a0 + 0] = t0
					t0 = mem64[stk_p + 8]
					mem64[a0 + 8] = t0
					t0 = mem64[stk_p + 16]
					mem64[a0 + 16] = t0
					t0 = mem64[stk_p + 24]
					mem64[a0 + 24] = t0
					t0 = mem64[a1 + 0]
					mem64[a0 + 32] = t0
					t0 = mem64[a1 + 8]
					mem64[a0 + 40] = t0
					t0 = mem64[a1 + 16]
					mem64[a0 + 48] = t0
					t0 = mem64[a1 + 24]
					mem64[a0 + 56] = t0

					t0 = 0
					mem64[stack + frame.cmeta + _CompressMeta.ctr] = t0
					t0 = 64
					mem32[stack + frame.cmeta + _CompressMeta.blk_len] = t0
					t0 = mem8[ctx + Blake3Ctx.flags]
					t0 |= B3_PARENT
					mem32[stack + frame.cmeta + _CompressMeta.flags] = t0
					a0 = ctx
					a0 += Blake3Ctx.key
					addr_stack @a1, frame.pblk
					addr_stack @a2, frame.out16
					addr_stack @a3, frame.cmeta
					invoke compress

					addr_stack @a0, frame.out16
					addr_stack @a1, frame.new_cv
					t0 = mem64[a0 + 0]
					mem64[a1 + 0] = t0
					t0 = mem64[a0 + 8]
					mem64[a1 + 8] = t0
					t0 = mem64[a0 + 16]
					mem64[a1 + 16] = t0
					t0 = mem64[a0 + 24]
					mem64[a1 + 24] = t0
					cctr >>= 1
				end

				// Push new_cv onto cv_stack
				t0 = mem8[ctx + Blake3Ctx.cv_stack_n]
				t1 = t0
				t1 += 1
				mem8[ctx + Blake3Ctx.cv_stack_n] = t1
				t0 <<= 5
				stk_p = ctx
				stk_p += Blake3Ctx.cv_stack
				stk_p += t0
				addr_stack @a0, frame.new_cv
				t0 = mem64[a0 + 0]
				mem64[stk_p + 0] = t0
				t0 = mem64[a0 + 8]
				mem64[stk_p + 8] = t0
				t0 = mem64[a0 + 16]
				mem64[stk_p + 16] = t0
				t0 = mem64[a0 + 24]
				mem64[stk_p + 24] = t0

				// Reset current chunk state to key, buf_len=0, blocks_c=0
				a0 = ctx
				a0 += Blake3Ctx.key
				t0 = mem64[a0 + 0]
				mem64[ctx + 0] = t0
				t0 = mem64[a0 + 8]
				mem64[ctx + 8] = t0
				t0 = mem64[a0 + 16]
				mem64[ctx + 16] = t0
				t0 = mem64[a0 + 24]
				mem64[ctx + 24] = t0
				t0 = 0
				mem8[ctx + Blake3Ctx.buf_len] = t0
				mem8[ctx + Blake3Ctx.blocks_c] = t0
			end
		end
		ret
	end

// finish(arg0=Blake3Ctx*, arg1=u8* out, arg2=out_len)
// Supports arbitrary XOF output length! Does not corrupt ctx if called once.
align 16
finish:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1, olen_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, outp @ abi.s1, rem @ abi.s2
		let blen @ abi.s3, stkn @ abi.s4

		if olen_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out16: u32[16], rblk: u8[64], rcv: u32[8], rlen: u32, rflg: u32, xof_c: u64, cmeta: _CompressMeta), align 16
			ctx = ctx_in
			outp = out_in
			rem = olen_in

			// Copy & zero-pad final chunk block into rblk[64]
			blen = mem8[ctx + Blake3Ctx.buf_len]
			addr_stack @a0, frame.rblk
			a1 = ctx
			a1 += Blake3Ctx.buf
			t0 = 0
			while t0 <u 64 do
				if t0 <u blen then
					t1 = mem8[a1 + t0]
				else
					t1 = 0
				end
				mem8[a0 + t0] = t1
				t0 += 1
			end

			// Copy ctx->cv -> rcv
			addr_stack @a0, frame.rcv
			t0 = 0
			while t0 <u 8 do
				t1 = mem32[ctx + t0 * 4]
				mem32[a0 + t0 * 4] = t1
				t0 += 1
			end

			// Chunk block flags: flags | CHUNK_END | (blocks_c==0 ? CHUNK_START : 0)
			t0 = mem8[ctx + Blake3Ctx.flags]
			t0 |= B3_CHUNK_END
			t1 = mem8[ctx + Blake3Ctx.blocks_c]
			if t1 == 0 then
				t0 |= B3_CHUNK_START
			end
			mem32[stack + frame.rlen] = blen
			mem32[stack + frame.rflg] = t0

			stkn = mem8[ctx + Blake3Ctx.cv_stack_n]
			if stkn ~= 0 then
				// Multi-chunk message: compress final chunk first -> out16[0..7]
				t0 = mem64[ctx + Blake3Ctx.chunk_ctr]
				mem64[stack + frame.cmeta + _CompressMeta.ctr] = t0
				t0 = mem32[stack + frame.rlen]
				mem32[stack + frame.cmeta + _CompressMeta.blk_len] = t0
				t0 = mem32[stack + frame.rflg]
				mem32[stack + frame.cmeta + _CompressMeta.flags] = t0
				addr_stack @a0, frame.rcv
				addr_stack @a1, frame.rblk
				addr_stack @a2, frame.out16
				addr_stack @a3, frame.cmeta
				invoke compress

				// Pop cv_stack entries from top down; last pop forms the root node
				while stkn ~= 0 do
					stkn -= 1
					t0 = stkn
					t0 <<= 5
					a0 = ctx
					a0 += Blake3Ctx.cv_stack
					a0 += t0
					addr_stack @a1, frame.rblk
					addr_stack @a2, frame.out16
					a3 = a1
					a3 += 32
					t0 = 0
					while t0 <u 8 do
						t1 = mem32[a0 + t0 * 4]
						mem32[a1 + t0 * 4] = t1
						t1 = mem32[a2 + t0 * 4]
						mem32[a3 + t0 * 4] = t1
						t0 += 1
					end

					// Root CV for parent nodes is ctx->key
					a0 = ctx
					a0 += Blake3Ctx.key
					addr_stack @a1, frame.rcv
					t0 = 0
					while t0 <u 8 do
						t1 = mem32[a0 + t0 * 4]
						mem32[a1 + t0 * 4] = t1
						t0 += 1
					end
					t0 = 64
					mem32[stack + frame.rlen] = t0
					t0 = mem8[ctx + Blake3Ctx.flags]
					t0 |= B3_PARENT
					mem32[stack + frame.rflg] = t0

					if stkn ~= 0 then
						t0 = 0
						mem64[stack + frame.cmeta + _CompressMeta.ctr] = t0
						t0 = 64
						mem32[stack + frame.cmeta + _CompressMeta.blk_len] = t0
						t0 = mem32[stack + frame.rflg]
						mem32[stack + frame.cmeta + _CompressMeta.flags] = t0
						addr_stack @a0, frame.rcv
						addr_stack @a1, frame.rblk
						addr_stack @a2, frame.out16
						addr_stack @a3, frame.cmeta
						invoke compress
					end
				end
			end

			// Root XOF output loop (counter = 0, 1, 2, ... producing 64 bytes/block)
			t0 = 0
			mem64[stack + frame.xof_c] = t0
			while rem ~= 0 do
				t0 = mem64[stack + frame.xof_c]
				mem64[stack + frame.cmeta + _CompressMeta.ctr] = t0
				t0 = mem32[stack + frame.rlen]
				mem32[stack + frame.cmeta + _CompressMeta.blk_len] = t0
				t0 = mem32[stack + frame.rflg]
				t0 |= B3_ROOT
				mem32[stack + frame.cmeta + _CompressMeta.flags] = t0
				addr_stack @a0, frame.rcv
				addr_stack @a1, frame.rblk
				addr_stack @a2, frame.out16
				addr_stack @a3, frame.cmeta
				invoke compress

				a0 = rem
				if a0 >u 64 then
					a0 = 64
				end
				addr_stack @a1, frame.out16
				t0 = 0
				while t0 <u a0 do
					t1 = mem8[a1 + t0]
					mem8[outp + t0] = t1
					t0 += 1
				end
				outp += a0
				rem -= a0
				t0 = mem64[stack + frame.xof_c]
				t0 += 1
				mem64[stack + frame.xof_c] = t0
			end
		end
		ret
	end

// hash(arg0=data, arg1=len, arg2=out, arg3=out_len)
align 16
hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, olen_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2, olen @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ctx: Blake3Ctx), align 16
			dp = data_in
			dlen = len_in
			outp = out_in
			olen = olen_in
			addr_stack @a0, frame.ctx
			invoke init
			addr_stack @a0, frame.ctx
			a1 = dp
			a2 = dlen
			invoke update
			addr_stack @a0, frame.ctx
			a1 = outp
			a2 = olen
			invoke finish
		end
		ret
	end

end

// ============================================================================
// x86-64 AVX2 8-Chunk Parallel SIMD Region (text_avx2)
// ============================================================================
if_arch x86_64
	if_abi win64_x64
	else

		contract b3_transpose8x8_avx2
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rdi, ymm0..ymm15, flags
			stack_max 0
			stack_net 0
		end

		contract hash8_chunks_avx2
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm15, flags
			stack_max 1088
			stack_net 0
		end

		contract update_avx2
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm15, flags
			stack_max 1664
			stack_net 0
		end

		contract hash_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm15, flags
			stack_max 3712
			stack_net 0
		end

		// AVX2 8-chunk lockstep parallel Merkle-tree engine for BLAKE3 (explicitly gate via std/arch/cpu.asm::has_avx2).
		// Compresses 8 independent 1,024-byte chunks (8 KiB) simultaneously across 8x32-bit YMM lanes!
		region text_avx2, align=32, requires=avx2

		align 32
		b3_shuf_r16:
			byte 2,3,0,1, 6,7,4,5, 10,11,8,9, 14,15,12,13, 2,3,0,1, 6,7,4,5, 10,11,8,9, 14,15,12,13
		b3_shuf_r8:
			byte 1,2,3,0, 5,6,7,4, 9,10,11,8, 13,14,15,12, 1,2,3,0, 5,6,7,4, 9,10,11,8, 13,14,15,12

			// b3_transpose8x8_avx2(rdi=src, rsi=dst_256B, rdx=src_row_stride)
			// Transposes 8 rows of 8 u32s (at stride rdx) into 8 contiguous 32-byte columns at [rsi].
			align 16
		b3_transpose8x8_avx2:
			vmovdqu ymm0, ymmword [rdi]
			add rdi, rdx
			vmovdqu ymm1, ymmword [rdi]
			add rdi, rdx
			vmovdqu ymm2, ymmword [rdi]
			add rdi, rdx
			vmovdqu ymm3, ymmword [rdi]
			add rdi, rdx
			vmovdqu ymm4, ymmword [rdi]
			add rdi, rdx
			vmovdqu ymm5, ymmword [rdi]
			add rdi, rdx
			vmovdqu ymm6, ymmword [rdi]
			add rdi, rdx
			vmovdqu ymm7, ymmword [rdi]

			vpunpckldq ymm8,  ymm0, ymm1
			vpunpckhdq ymm9,  ymm0, ymm1
			vpunpckldq ymm10, ymm2, ymm3
			vpunpckhdq ymm11, ymm2, ymm3
			vpunpckldq ymm12, ymm4, ymm5
			vpunpckhdq ymm13, ymm4, ymm5
			vpunpckldq ymm14, ymm6, ymm7
			vpunpckhdq ymm15, ymm6, ymm7

			vpunpcklqdq ymm0, ymm8,  ymm10
			vpunpckhqdq ymm1, ymm8,  ymm10
			vpunpcklqdq ymm2, ymm9,  ymm11
			vpunpckhqdq ymm3, ymm9,  ymm11
			vpunpcklqdq ymm4, ymm12, ymm14
			vpunpckhqdq ymm5, ymm12, ymm14
			vpunpcklqdq ymm6, ymm13, ymm15
			vpunpckhqdq ymm7, ymm13, ymm15

			vperm2i128 ymm8,  ymm0, ymm4, 0x20
			vperm2i128 ymm9,  ymm1, ymm5, 0x20
			vperm2i128 ymm10, ymm2, ymm6, 0x20
			vperm2i128 ymm11, ymm3, ymm7, 0x20
			vperm2i128 ymm12, ymm0, ymm4, 0x31
			vperm2i128 ymm13, ymm1, ymm5, 0x31
			vperm2i128 ymm14, ymm2, ymm6, 0x31
			vperm2i128 ymm15, ymm3, ymm7, 0x31

			vmovdqu ymmword [rsi + 0],   ymm8
			vmovdqu ymmword [rsi + 32],  ymm9
			vmovdqu ymmword [rsi + 64],  ymm10
			vmovdqu ymmword [rsi + 96],  ymm11
			vmovdqu ymmword [rsi + 128], ymm12
			vmovdqu ymmword [rsi + 160], ymm13
			vmovdqu ymmword [rsi + 192], ymm14
			vmovdqu ymmword [rsi + 224], ymm15
			ret

			// hash8_chunks_avx2(rdi=const u8* in_8k, rsi=u64 start_ctr, rdx=u8* out_8cvs_256B)
			// Compresses 8 contiguous 1,024-byte chunks (8,192 bytes) in 8-way AVX2 lockstep!
			align 16
		hash8_chunks_avx2:
			frame save rbx, r12, r13, r14, locals(cv_v: u32[64], m_v: u32[128], sv: u32[32], ctr_lo: u32[8], ctr_hi: u32[8], out_p: u64, in_p: u64), align 16
				mov [rsp + frame.in_p], rdi
				mov [rsp + frame.out_p], rdx

				// Precompute ctr_lo[0..7] and ctr_hi[0..7] for start_ctr + 0..7
				xor ecx, ecx
			.mk_ctr:
				lea rax, [rsi + rcx]
				mov [rsp + frame.ctr_lo + rcx * 4], eax
				shr rax, 32
				mov [rsp + frame.ctr_hi + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .mk_ctr

				// Initialize cv_v[0..7] = broadcast(b3_iv[0..7])
				lea r8, [rel b3_iv]
				xor ecx, ecx
			.init_cv:
				vpbroadcastd ymm0, dword [r8 + rcx * 4]
				mov eax, ecx
				shl eax, 5
				lea r9, [rsp + frame.cv_v]
				vmovdqu ymmword [r9 + rax], ymm0
				add ecx, 1
				cmp ecx, 8
				jb .init_cv

				// Loop over 16 blocks (b = 0..15, each 64B inside each 1024B chunk)
				xor ebx, ebx
			.blk_lp:
				// Transpose 8x16 u32 message words into m_v[0..15] (512 bytes)
				mov eax, ebx
				shl eax, 6                          // b * 64
				mov rdi, [rsp + frame.in_p]
				add rdi, rax
				lea rsi, [rsp + frame.m_v]
				mov edx, 1024
				call b3_transpose8x8_avx2

				mov eax, ebx
				shl eax, 6
				add eax, 32
				mov rdi, [rsp + frame.in_p]
				add rdi, rax
				lea rsi, [rsp + frame.m_v + 256]
				mov edx, 1024
				call b3_transpose8x8_avx2

				// Load v[0..7] = cv_v[0..7], v[8..11] = IV[0..3]
				lea r9, [rsp + frame.cv_v]
				vmovdqu ymm0,  ymmword [r9 + 0]
				vmovdqu ymm1,  ymmword [r9 + 32]
				vmovdqu ymm2,  ymmword [r9 + 64]
				vmovdqu ymm3,  ymmword [r9 + 96]
				vmovdqu ymm4,  ymmword [r9 + 128]
				vmovdqu ymm5,  ymmword [r9 + 160]
				vmovdqu ymm6,  ymmword [r9 + 192]
				vmovdqu ymm7,  ymmword [r9 + 224]
				lea r8, [rel b3_iv]
				vpbroadcastd ymm8,  dword [r8 + 0]
				vpbroadcastd ymm9,  dword [r8 + 4]
				vpbroadcastd ymm10, dword [r8 + 8]
				vpbroadcastd ymm11, dword [r8 + 12]

				// Setup sv[0..3] = [ctr_lo, ctr_hi, 64, flags(b==0 ? 1 : (b==15 ? 2 : 0))]
				vmovdqu ymm12, ymmword [rsp + frame.ctr_lo]
				vmovdqu ymmword [rsp + frame.sv + 0], ymm12
				vmovdqu ymm12, ymmword [rsp + frame.ctr_hi]
				vmovdqu ymmword [rsp + frame.sv + 32], ymm12
				mov eax, 64
				vmovd xmm12, eax
				vpbroadcastd ymm12, xmm12
				vmovdqu ymmword [rsp + frame.sv + 64], ymm12
				xor eax, eax
				test ebx, ebx
				jnz .chk_end
				mov eax, B3_CHUNK_START
				jmp .set_flg
			.chk_end:
				cmp ebx, 15
				jne .set_flg
				mov eax, B3_CHUNK_END
			.set_flg:
				vmovd xmm12, eax
				vpbroadcastd ymm12, xmm12
				vmovdqu ymmword [rsp + frame.sv + 96], ymm12

				// Load rotate masks into ymm14 (ror16) & ymm15 (ror8)
				vmovdqa ymm14, ymmword [rel b3_shuf_r16]
				vmovdqa ymm15, ymmword [rel b3_shuf_r8]

				// 7 rounds of 8-way AVX2 BLAKE3
				lea r12, [rsp + frame.m_v]
				lea r13, [rsp + frame.sv]
				lea r14, [rel b3_sched]
				xor edx, edx
			.rnd_lp:
				mov eax, edx
				shl eax, 4
				lea rcx, [r14 + rax]                // s = &b3_sched[r*16]

				// Col 0: G(v0, v4, v8, sv0, s[0], s[1])
				vmovdqu ymm12, ymmword [r13 + 0]
				movzx eax, byte [rcx + 0]
				shl eax, 5
				vpaddd ymm0, ymm0, ymm4
				vpaddd ymm0, ymm0, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm0
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm8, ymm8, ymm12
				vpxor ymm4, ymm4, ymm8
				vpsrld ymm13, ymm4, 12
				vpslld ymm4, ymm4, 20
				vpxor ymm4, ymm4, ymm13
				movzx eax, byte [rcx + 1]
				shl eax, 5
				vpaddd ymm0, ymm0, ymm4
				vpaddd ymm0, ymm0, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm0
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm8, ymm8, ymm12
				vpxor ymm4, ymm4, ymm8
				vpsrld ymm13, ymm4, 7
				vpslld ymm4, ymm4, 25
				vpxor ymm4, ymm4, ymm13
				vmovdqu ymmword [r13 + 0], ymm12

				// Col 1: G(v1, v5, v9, sv1, s[2], s[3])
				vmovdqu ymm12, ymmword [r13 + 32]
				movzx eax, byte [rcx + 2]
				shl eax, 5
				vpaddd ymm1, ymm1, ymm5
				vpaddd ymm1, ymm1, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm1
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm9, ymm9, ymm12
				vpxor ymm5, ymm5, ymm9
				vpsrld ymm13, ymm5, 12
				vpslld ymm5, ymm5, 20
				vpxor ymm5, ymm5, ymm13
				movzx eax, byte [rcx + 3]
				shl eax, 5
				vpaddd ymm1, ymm1, ymm5
				vpaddd ymm1, ymm1, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm1
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm9, ymm9, ymm12
				vpxor ymm5, ymm5, ymm9
				vpsrld ymm13, ymm5, 7
				vpslld ymm5, ymm5, 25
				vpxor ymm5, ymm5, ymm13
				vmovdqu ymmword [r13 + 32], ymm12

				// Col 2: G(v2, v6, v10, sv2, s[4], s[5])
				vmovdqu ymm12, ymmword [r13 + 64]
				movzx eax, byte [rcx + 4]
				shl eax, 5
				vpaddd ymm2, ymm2, ymm6
				vpaddd ymm2, ymm2, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm2
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm10, ymm10, ymm12
				vpxor ymm6, ymm6, ymm10
				vpsrld ymm13, ymm6, 12
				vpslld ymm6, ymm6, 20
				vpxor ymm6, ymm6, ymm13
				movzx eax, byte [rcx + 5]
				shl eax, 5
				vpaddd ymm2, ymm2, ymm6
				vpaddd ymm2, ymm2, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm2
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm10, ymm10, ymm12
				vpxor ymm6, ymm6, ymm10
				vpsrld ymm13, ymm6, 7
				vpslld ymm6, ymm6, 25
				vpxor ymm6, ymm6, ymm13
				vmovdqu ymmword [r13 + 64], ymm12

				// Col 3: G(v3, v7, v11, sv3, s[6], s[7])
				vmovdqu ymm12, ymmword [r13 + 96]
				movzx eax, byte [rcx + 6]
				shl eax, 5
				vpaddd ymm3, ymm3, ymm7
				vpaddd ymm3, ymm3, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm3
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm11, ymm11, ymm12
				vpxor ymm7, ymm7, ymm11
				vpsrld ymm13, ymm7, 12
				vpslld ymm7, ymm7, 20
				vpxor ymm7, ymm7, ymm13
				movzx eax, byte [rcx + 7]
				shl eax, 5
				vpaddd ymm3, ymm3, ymm7
				vpaddd ymm3, ymm3, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm3
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm11, ymm11, ymm12
				vpxor ymm7, ymm7, ymm11
				vpsrld ymm13, ymm7, 7
				vpslld ymm7, ymm7, 25
				vpxor ymm7, ymm7, ymm13
				// Keep sv3 live in ymm12 for Diag 0!

				// Diag 0: G(v0, v5, v10, sv3=ymm12, s[8], s[9])
				movzx eax, byte [rcx + 8]
				shl eax, 5
				vpaddd ymm0, ymm0, ymm5
				vpaddd ymm0, ymm0, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm0
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm10, ymm10, ymm12
				vpxor ymm5, ymm5, ymm10
				vpsrld ymm13, ymm5, 12
				vpslld ymm5, ymm5, 20
				vpxor ymm5, ymm5, ymm13
				movzx eax, byte [rcx + 9]
				shl eax, 5
				vpaddd ymm0, ymm0, ymm5
				vpaddd ymm0, ymm0, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm0
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm10, ymm10, ymm12
				vpxor ymm5, ymm5, ymm10
				vpsrld ymm13, ymm5, 7
				vpslld ymm5, ymm5, 25
				vpxor ymm5, ymm5, ymm13
				vmovdqu ymmword [r13 + 96], ymm12

				// Diag 1: G(v1, v6, v11, sv0, s[10], s[11])
				vmovdqu ymm12, ymmword [r13 + 0]
				movzx eax, byte [rcx + 10]
				shl eax, 5
				vpaddd ymm1, ymm1, ymm6
				vpaddd ymm1, ymm1, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm1
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm11, ymm11, ymm12
				vpxor ymm6, ymm6, ymm11
				vpsrld ymm13, ymm6, 12
				vpslld ymm6, ymm6, 20
				vpxor ymm6, ymm6, ymm13
				movzx eax, byte [rcx + 11]
				shl eax, 5
				vpaddd ymm1, ymm1, ymm6
				vpaddd ymm1, ymm1, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm1
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm11, ymm11, ymm12
				vpxor ymm6, ymm6, ymm11
				vpsrld ymm13, ymm6, 7
				vpslld ymm6, ymm6, 25
				vpxor ymm6, ymm6, ymm13
				vmovdqu ymmword [r13 + 0], ymm12

				// Diag 2: G(v2, v7, v8, sv1, s[12], s[13])
				vmovdqu ymm12, ymmword [r13 + 32]
				movzx eax, byte [rcx + 12]
				shl eax, 5
				vpaddd ymm2, ymm2, ymm7
				vpaddd ymm2, ymm2, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm2
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm8, ymm8, ymm12
				vpxor ymm7, ymm7, ymm8
				vpsrld ymm13, ymm7, 12
				vpslld ymm7, ymm7, 20
				vpxor ymm7, ymm7, ymm13
				movzx eax, byte [rcx + 13]
				shl eax, 5
				vpaddd ymm2, ymm2, ymm7
				vpaddd ymm2, ymm2, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm2
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm8, ymm8, ymm12
				vpxor ymm7, ymm7, ymm8
				vpsrld ymm13, ymm7, 7
				vpslld ymm7, ymm7, 25
				vpxor ymm7, ymm7, ymm13
				vmovdqu ymmword [r13 + 32], ymm12

				// Diag 3: G(v3, v4, v9, sv2, s[14], s[15])
				vmovdqu ymm12, ymmword [r13 + 64]
				movzx eax, byte [rcx + 14]
				shl eax, 5
				vpaddd ymm3, ymm3, ymm4
				vpaddd ymm3, ymm3, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm3
				vpshufb ymm12, ymm12, ymm14
				vpaddd ymm9, ymm9, ymm12
				vpxor ymm4, ymm4, ymm9
				vpsrld ymm13, ymm4, 12
				vpslld ymm4, ymm4, 20
				vpxor ymm4, ymm4, ymm13
				movzx eax, byte [rcx + 15]
				shl eax, 5
				vpaddd ymm3, ymm3, ymm4
				vpaddd ymm3, ymm3, ymmword [r12 + rax]
				vpxor ymm12, ymm12, ymm3
				vpshufb ymm12, ymm12, ymm15
				vpaddd ymm9, ymm9, ymm12
				vpxor ymm4, ymm4, ymm9
				vpsrld ymm13, ymm4, 7
				vpslld ymm4, ymm4, 25
				vpxor ymm4, ymm4, ymm13
				vmovdqu ymmword [r13 + 64], ymm12

				add edx, 1
				cmp edx, 7
				jb .rnd_lp

				// Update cv_v[0..7] = v[0..7] ^ v[8..15]
				lea r9, [rsp + frame.cv_v]
				vpxor ymm0, ymm0, ymm8
				vpxor ymm1, ymm1, ymm9
				vpxor ymm2, ymm2, ymm10
				vpxor ymm3, ymm3, ymm11
				vpxor ymm4, ymm4, ymmword [r13 + 0]
				vpxor ymm5, ymm5, ymmword [r13 + 32]
				vpxor ymm6, ymm6, ymmword [r13 + 64]
				vpxor ymm7, ymm7, ymmword [r13 + 96]
				vmovdqu ymmword [r9 + 0],   ymm0
				vmovdqu ymmword [r9 + 32],  ymm1
				vmovdqu ymmword [r9 + 64],  ymm2
				vmovdqu ymmword [r9 + 96],  ymm3
				vmovdqu ymmword [r9 + 128], ymm4
				vmovdqu ymmword [r9 + 160], ymm5
				vmovdqu ymmword [r9 + 192], ymm6
				vmovdqu ymmword [r9 + 224], ymm7

				add ebx, 1
				cmp ebx, 16
				jb .blk_lp

				// Transpose cv_v[0..7] -> 8 contiguous 32-byte CVs at [out_p]
				lea rdi, [rsp + frame.cv_v]
				mov rsi, [rsp + frame.out_p]
				mov edx, 32
				call b3_transpose8x8_avx2
				vzeroupper
			end
			ret

			// update_avx2(rdi=Blake3Ctx*, rsi=const u8* data, rdx=len)
			// Uses 8-chunk lockstep AVX2 compression whenever chunk-aligned and strictly > 8192 bytes remain!
			align 16
		update_avx2:
			frame save rbx, r12, r13, r14, locals(cvs8: u32[64], new_cv: u32[8], pblk: u8[64], out16: u32[16], meta: _CompressMeta, ci: u32, pad0: u32), align 16
				mov rbx, rdi
				mov r12, rsi
				mov r13, rdx

				// Fast path: if chunk-aligned (buf_len==0 && blocks_c==0) and > 8192 bytes remain, batch 8 KiB at a time!
				// First, if we are mid-chunk and have >= 9216 bytes remaining, finish the current chunk to align to 1024B.
				cmp r13, 9216
				jb .chk_fast
				movzx eax, byte [rbx + Blake3Ctx.blocks_c]
				movzx ecx, byte [rbx + Blake3Ctx.buf_len]
				mov edx, eax
				shl edx, 6
				add edx, ecx
				test edx, edx
				jz .fast_lp
				// Feed (1024 - edx) bytes to reach exact end of current chunk, then 1 more? Better: feed (1024 - edx) + flush!
				mov r14d, 1024
				sub r14d, edx
				test r14d, r14d
				jz .flush_cur
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r14
				call update
				add r12, r14
				sub r13, r14
			.flush_cur:
				// Finish the now-full chunk (blocks_c==15 && buf_len==64) since > 8192 bytes still follow!
				mov rax, [rbx + Blake3Ctx.chunk_ctr]
				mov [rsp + frame.meta + _CompressMeta.ctr], rax
				mov dword [rsp + frame.meta + _CompressMeta.blk_len], 64
				movzx eax, byte [rbx + Blake3Ctx.flags]
				or eax, B3_CHUNK_END
				mov [rsp + frame.meta + _CompressMeta.flags], eax
				mov rdi, rbx
				lea rsi, [rbx + Blake3Ctx.buf]
				lea rdx, [rsp + frame.out16]
				lea rcx, [rsp + frame.meta]
				call compress
				xor ecx, ecx
			.fc_cp:
				mov eax, [rsp + frame.out16 + rcx * 4]
				mov [rsp + frame.new_cv + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .fc_cp
				mov r14, [rbx + Blake3Ctx.chunk_ctr]
				add r14, 1
				mov [rbx + Blake3Ctx.chunk_ctr], r14
			.fc_mg:
				test r14, 1
				jnz .fc_push
				movzx eax, byte [rbx + Blake3Ctx.cv_stack_n]
				sub eax, 1
				mov [rbx + Blake3Ctx.cv_stack_n], al
				shl eax, 5
				lea r8, [rbx + Blake3Ctx.cv_stack]
				add r8, rax
				xor ecx, ecx
			.fc_pb:
				mov eax, [r8 + rcx * 4]
				mov [rsp + frame.pblk + rcx * 4], eax
				mov eax, [rsp + frame.new_cv + rcx * 4]
				mov [rsp + frame.pblk + 32 + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .fc_pb
				xor eax, eax
				mov [rsp + frame.meta + _CompressMeta.ctr], rax
				mov dword [rsp + frame.meta + _CompressMeta.blk_len], 64
				movzx eax, byte [rbx + Blake3Ctx.flags]
				or eax, B3_PARENT
				mov [rsp + frame.meta + _CompressMeta.flags], eax
				lea rdi, [rbx + Blake3Ctx.key]
				lea rsi, [rsp + frame.pblk]
				lea rdx, [rsp + frame.out16]
				lea rcx, [rsp + frame.meta]
				call compress
				xor ecx, ecx
			.fc_pc:
				mov eax, [rsp + frame.out16 + rcx * 4]
				mov [rsp + frame.new_cv + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .fc_pc
				shr r14, 1
				jmp .fc_mg
			.fc_push:
				movzx eax, byte [rbx + Blake3Ctx.cv_stack_n]
				mov edx, eax
				add edx, 1
				mov [rbx + Blake3Ctx.cv_stack_n], dl
				shl eax, 5
				lea r8, [rbx + Blake3Ctx.cv_stack]
				add r8, rax
				xor ecx, ecx
			.fc_st:
				mov eax, [rsp + frame.new_cv + rcx * 4]
				mov [r8 + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .fc_st
				xor ecx, ecx
			.fc_rst:
				mov eax, [rbx + Blake3Ctx.key + rcx * 4]
				mov [rbx + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .fc_rst
				mov byte [rbx + Blake3Ctx.buf_len], 0
				mov byte [rbx + Blake3Ctx.blocks_c], 0

			.chk_fast:
				movzx eax, byte [rbx + Blake3Ctx.blocks_c]
				movzx ecx, byte [rbx + Blake3Ctx.buf_len]
				or eax, ecx
				jnz .tail
			.fast_lp:
				cmp r13, 8192
				jbe .tail

				// Hash 8 chunks (8,192 bytes) in parallel with AVX2!
				mov rdi, r12
				mov rsi, [rbx + Blake3Ctx.chunk_ctr]
				lea rdx, [rsp + frame.cvs8]
				call hash8_chunks_avx2

				// Push & merge all 8 chunk CVs onto the Merkle stack
				mov dword [rsp + frame.ci], 0
			.ci_lp:
				mov eax, [rsp + frame.ci]
				cmp eax, 8
				jae .batch_adv
				shl eax, 5
				lea rsi, [rsp + frame.cvs8]
				add rsi, rax
				xor ecx, ecx
			.ci_cp:
				mov eax, [rsi + rcx * 4]
				mov [rsp + frame.new_cv + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .ci_cp

				mov r14, [rbx + Blake3Ctx.chunk_ctr]
				add r14, 1
				mov [rbx + Blake3Ctx.chunk_ctr], r14
			.ci_mg:
				test r14, 1
				jnz .ci_push
				movzx eax, byte [rbx + Blake3Ctx.cv_stack_n]
				sub eax, 1
				mov [rbx + Blake3Ctx.cv_stack_n], al
				shl eax, 5
				lea r8, [rbx + Blake3Ctx.cv_stack]
				add r8, rax
				xor ecx, ecx
			.ci_pb:
				mov eax, [r8 + rcx * 4]
				mov [rsp + frame.pblk + rcx * 4], eax
				mov eax, [rsp + frame.new_cv + rcx * 4]
				mov [rsp + frame.pblk + 32 + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .ci_pb
				xor eax, eax
				mov [rsp + frame.meta + _CompressMeta.ctr], rax
				mov dword [rsp + frame.meta + _CompressMeta.blk_len], 64
				movzx eax, byte [rbx + Blake3Ctx.flags]
				or eax, B3_PARENT
				mov [rsp + frame.meta + _CompressMeta.flags], eax
				lea rdi, [rbx + Blake3Ctx.key]
				lea rsi, [rsp + frame.pblk]
				lea rdx, [rsp + frame.out16]
				lea rcx, [rsp + frame.meta]
				call compress
				xor ecx, ecx
			.ci_pc:
				mov eax, [rsp + frame.out16 + rcx * 4]
				mov [rsp + frame.new_cv + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .ci_pc
				shr r14, 1
				jmp .ci_mg
			.ci_push:
				movzx eax, byte [rbx + Blake3Ctx.cv_stack_n]
				mov edx, eax
				add edx, 1
				mov [rbx + Blake3Ctx.cv_stack_n], dl
				shl eax, 5
				lea r8, [rbx + Blake3Ctx.cv_stack]
				add r8, rax
				xor ecx, ecx
			.ci_st:
				mov eax, [rsp + frame.new_cv + rcx * 4]
				mov [r8 + rcx * 4], eax
				add ecx, 1
				cmp ecx, 8
				jb .ci_st
				add dword [rsp + frame.ci], 1
				jmp .ci_lp

			.batch_adv:
				add r12, 8192
				sub r13, 8192
				jmp .fast_lp

			.tail:
				test r13, r13
				jz .done
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r13
				call update
			.done:
			end
			ret

			// hash_avx2(rdi=data, rsi=len, rdx=out, rcx=out_len)
			align 16
		hash_avx2:
			frame save rbx, r12, r13, r14, locals(ctx: Blake3Ctx), align 16
				mov rbx, rdi
				mov r12, rsi
				mov r13, rdx
				mov r14, rcx
				lea rdi, [rsp + frame.ctx]
				call init
				lea rdi, [rsp + frame.ctx]
				mov rsi, rbx
				mov rdx, r12
				call update_avx2
				lea rdi, [rsp + frame.ctx]
				mov rsi, r13
				mov rdx, r14
				call finish
			end
			ret

		end
	end
end
