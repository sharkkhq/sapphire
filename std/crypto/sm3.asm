// std/crypto/sm3.asm — Layer 1: Portable ISO/IEC 10118-3 / GB/T 32905 SM3 Cryptographic Hash
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`), --no-simd, pin-safe.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Structs
// ============================================================================

DIGEST_SIZE = 32
BLOCK_SIZE  = 64

struct Sm3State
	state:   u32[8]             // +0..31   V0..V7
	total:   u64                // +32..39  total message bytes hashed
	buf_len: u32                // +40..43  buffered bytes (0..63)
	pad0:    u32                // +44..47
	buf:     u8[64]             // +48..111 partial 64-byte block
end
assert Sm3State.SIZE == 112
assert Sm3State.state == 0
assert Sm3State.total == 32
assert Sm3State.buf_len == 40
assert Sm3State.buf == 48

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _compress
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

// hydro: function init(st: *Sm3State)
contract init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function update(st: *Sm3State, data: *const u8, len: usize)
contract update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function finish(st: *Sm3State, out32: *u8)
contract finish
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function hash(data: *const u8, len: usize, out32: *u8)
contract hash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

align 16
_sm3_iv:
	dword 0x7380166f, 0x4914b2b9, 0x172442d7, 0xda8a0600
	dword 0xa96f30bc, 0x163138aa, 0xe38dee4d, 0xb0fb0e4e

	align 16
_sm3_tconst:
	dword 0x79cc4519            // +0  T_j for 0 <= j <= 15
	dword 0x9d8a7a87            // +4  rol32(0x7a879d8a, 16) for j == 16

	// _compress(arg0=u32[8]* state, arg1=const u8[64]* block)
	align 16
_compress:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1
		let idx @ abi.arg2, wp @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, ve @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w: u32[68], st_p: u64, vf: u64, vg: u64, vh: u64, trot: u64, ss1: u64, ss2: u64), align 16
			mem64[stack + frame.st_p] = st_in
			addr_stack @wp, frame.w

			// 1. Load 16 big-endian u32 words into w[0..15]
			idx = 0
			while idx <u 16 do
				a0 = mem32[blk_in + idx * 4]
				a0 = bswap32(a0)
				mem32[wp + idx * 4] = a0
				idx += 1
			end

			// 2. Message expansion w[16..67]
			//    x = w[j-16] ^ w[j-9] ^ rol32(w[j-3], 15)
			//    w[j] = P1(x) ^ rol32(w[j-13], 7) ^ w[j-6]
			idx = 16
			while idx <u 68 do
				t0 := idx
				t0 -= 16
				a0 = mem32[wp + t0 * 4]

				t0 := idx
				t0 -= 9
				t1 = mem32[wp + t0 * 4]
				a0 ^= t1

				t0 := idx
				t0 -= 3
				t1 = mem32[wp + t0 * 4]
				t1 = rol32(t1, 15)
				a0 ^= t1

				// P1(a0) = a0 ^ rol32(a0, 15) ^ rol32(a0, 23)
				t0 = rol32(a0, 15)
				t1 = rol32(a0, 23)
				a0 ^= t0
				a0 ^= t1

				t0 := idx
				t0 -= 13
				t1 = mem32[wp + t0 * 4]
				t1 = rol32(t1, 7)
				a0 ^= t1

				t0 := idx
				t0 -= 6
				t1 = mem32[wp + t0 * 4]
				a0 ^= t1

				mem32[wp + idx * 4] = a0
				idx += 1
			end

			// 3. Load working variables A..H = state[0..7]
			t0 = mem64[stack + frame.st_p]
			va = mem32[t0 + 0]
			vb = mem32[t0 + 4]
			vc = mem32[t0 + 8]
			vd = mem32[t0 + 12]
			ve = mem32[t0 + 16]
			t1 = mem32[t0 + 20]
			mem64[stack + frame.vf] = t1
			t1 = mem32[t0 + 24]
			mem64[stack + frame.vg] = t1
			t1 = mem32[t0 + 28]
			mem64[stack + frame.vh] = t1

			// 4. 64 compression rounds
			addr.near @t0, _sm3_tconst
			t1 = mem32[t0 + 0]
			mem64[stack + frame.trot] = t1

			idx = 0
			while idx <u 64 do
				if idx == 16 then
					addr.near @t0, _sm3_tconst
					t1 = mem32[t0 + 4]
					mem64[stack + frame.trot] = t1
				end

				// SS1 = rol32(rol32(A, 12) + E + T_rot, 7)
				a0 = rol32(va, 12)
				t0 := a0
				t0 += ve
				t1 = mem64[stack + frame.trot]
				t0 += t1
				t0 = rol32(t0, 7)
				mem64[stack + frame.ss1] = t0

				// SS2 = SS1 ^ rol32(A, 12)
				t0 ^= a0
				mem64[stack + frame.ss2] = t0

				// Rotate T_rot left by 1 for next round
				t1 = rol32(t1, 1)
				mem64[stack + frame.trot] = t1

				// FF_j(A, B, C) -> a0, GG_j(E, F, G) -> a1
				if idx <u 16 then
					a0 := va
					a0 ^= vb
					a0 ^= vc

					a1 := ve
					t0 = mem64[stack + frame.vf]
					a1 ^= t0
					t0 = mem64[stack + frame.vg]
					a1 ^= t0
				else
					// FF = (A & B) | (A & C) | (B & C) = (A & (B | C)) | (B & C)
					a0 := vb
					a0 |= vc
					a0 &= va
					t0 := vb
					t0 &= vc
					a0 |= t0

					// GG = (E & F) | (~E & G)
					t0 = mem64[stack + frame.vf]
					a1 := ve
					a1 &= t0
					t0 = -1
					t0 ^= ve
					t1 = mem64[stack + frame.vg]
					t0 &= t1
					a1 |= t0
				end

				// TT1 = FF + D + SS2 + (W[j] ^ W[j+4])
				a0 += vd
				t0 = mem64[stack + frame.ss2]
				a0 += t0
				t0 = mem32[wp + idx * 4]
				t1 := idx
				t1 += 4
				t1 = mem32[wp + t1 * 4]
				t1 ^= t0
				a0 += t1
				a0 <<= 32
				a0 >>= 32

				// TT2 = GG + H + SS1 + W[j]
				t1 = mem64[stack + frame.vh]
				a1 += t1
				t1 = mem64[stack + frame.ss1]
				a1 += t1
				a1 += t0
				a1 <<= 32
				a1 >>= 32

				// State update:
				// D = C; C = rol32(B, 9); B = A; A = TT1
				vd := vc
				vc = rol32(vb, 9)
				vb := va
				va := a0

				// H = G; G = rol32(F, 19); F = E; E = P0(TT2)
				t0 = mem64[stack + frame.vg]
				mem64[stack + frame.vh] = t0
				t0 = mem64[stack + frame.vf]
				t0 = rol32(t0, 19)
				mem64[stack + frame.vg] = t0
				mem64[stack + frame.vf] = ve

				// P0(a1) = a1 ^ rol32(a1, 9) ^ rol32(a1, 17)
				t0 = rol32(a1, 9)
				t1 = rol32(a1, 17)
				ve := a1
				ve ^= t0
				ve ^= t1

				idx += 1
			end

			// 5. Davies-Meyer XOR back into state[0..7]
			t0 = mem64[stack + frame.st_p]
			t1 = mem32[t0 + 0]
			t1 ^= va
			mem32[t0 + 0] = t1

			t1 = mem32[t0 + 4]
			t1 ^= vb
			mem32[t0 + 4] = t1

			t1 = mem32[t0 + 8]
			t1 ^= vc
			mem32[t0 + 8] = t1

			t1 = mem32[t0 + 12]
			t1 ^= vd
			mem32[t0 + 12] = t1

			t1 = mem32[t0 + 16]
			t1 ^= ve
			mem32[t0 + 16] = t1

			t1 = mem32[t0 + 20]
			a0 = mem64[stack + frame.vf]
			t1 ^= a0
			mem32[t0 + 20] = t1

			t1 = mem32[t0 + 24]
			a0 = mem64[stack + frame.vg]
			t1 ^= a0
			mem32[t0 + 24] = t1

			t1 = mem32[t0 + 28]
			a0 = mem64[stack + frame.vh]
			t1 ^= a0
			mem32[t0 + 28] = t1
		end
		ret
	end

// init(arg0=Sm3State*)
align 16
init:
	do
		let st @ abi.arg0, iv_p @ abi.arg1, idx @ abi.arg2, tmp @ abi.t0

		if st == 0 then
			ret
		end
		addr.near @iv_p, _sm3_iv
		idx = 0
		while idx <u 8 do
			tmp = mem32[iv_p + idx * 4]
			mem32[st + idx * 4] = tmp
			idx += 1
		end
		tmp = 0
		mem64[st + Sm3State.total] = tmp
		mem32[st + Sm3State.buf_len] = tmp
		ret
	end

// update(arg0=Sm3State*, arg1=const u8* data, arg2=usize len)
align 16
update:
	do
		let st_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let st @ abi.s0, dp @ abi.s1, rem @ abi.s2, blen @ abi.s3, take @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1

		if st_in == 0 then
			ret
		end
		if len_in == 0 then
			ret
		end
		if data_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st := st_in
			dp := data_in
			rem := len_in

			t0 = mem64[st + Sm3State.total]
			t0 += rem
			mem64[st + Sm3State.total] = t0

			blen = mem32[st + Sm3State.buf_len]

			// Fill partial buffer if non-empty
			if blen ~= 0 then
				take = BLOCK_SIZE
				take -= blen
				if take >u rem then
					take := rem
				end
				a1 := st
				a1 += Sm3State.buf
				t0 = 0
				while t0 <u take do
					t1 = mem8[dp + t0]
					a0 := blen
					a0 += t0
					mem8[a1 + a0] = t1
					t0 += 1
				end
				blen += take
				dp += take
				rem -= take
				if blen == BLOCK_SIZE then
					a0 := st
					a1 := st
					a1 += Sm3State.buf
					invoke _compress
					blen = 0
				end
			end

			// Compress full 64-byte blocks directly from input
			while rem >=u BLOCK_SIZE do
				a0 := st
				a1 := dp
				invoke _compress
				dp += BLOCK_SIZE
				rem -= BLOCK_SIZE
			end

			// Copy trailing bytes into buffer
			if rem ~= 0 then
				a1 := st
				a1 += Sm3State.buf
				t0 = 0
				while t0 <u rem do
					t1 = mem8[dp + t0]
					mem8[a1 + t0] = t1
					t0 += 1
				end
				blen := rem
			end

			mem32[st + Sm3State.buf_len] = blen
		end
		ret
	end

// finish(arg0=Sm3State*, arg1=u8* out32)
align 16
finish:
	do
		let st_in @ abi.arg0, out_in @ abi.arg1
		let st @ abi.s0, op @ abi.s1, blen @ abi.s2, buf_p @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1

		if st_in == 0 then
			ret
		end
		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st := st_in
			op := out_in
			blen = mem32[st + Sm3State.buf_len]
			buf_p := st
			buf_p += Sm3State.buf

			// Append 0x80
			t0 = 0x80
			mem8[buf_p + blen] = t0
			blen += 1

			// If > 56 bytes in buffer, zero-pad to 64 and compress
			t0 = 0
			if blen >u 56 then
				while blen <u BLOCK_SIZE do
					mem8[buf_p + blen] = t0
					blen += 1
				end
				a0 := st
				a1 := buf_p
				invoke _compress
				blen = 0
			end

			// Zero-pad to byte 56
			t0 = 0
			while blen <u 56 do
				mem8[buf_p + blen] = t0
				blen += 1
			end

			// Append 64-bit big-endian bit length
			t0 = mem64[st + Sm3State.total]
			t0 <<= 3
			t0 = bswap64(t0)
			mem64[buf_p + 56] = t0

			a0 := st
			a1 := buf_p
			invoke _compress

			// Write 8 big-endian u32 words to out32
			t0 = 0
			while t0 <u 8 do
				t1 = mem32[st + t0 * 4]
				t1 = bswap32(t1)
				mem32[op + t0 * 4] = t1
				t0 += 1
			end
		end
		ret
	end

// hash(arg0=const u8* data, arg1=usize len, arg2=u8* out32)
align 16
hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, op @ abi.s2, st_p @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(st: u8[Sm3State.SIZE]), align 16
			dp := data_in
			dlen := len_in
			op := out_in
			addr_stack @st_p, frame.st

			a0 := st_p
			invoke init

			a0 := st_p
			a1 := dp
			a2 := dlen
			invoke update

			a0 := st_p
			a1 := op
			invoke finish
		end
		ret
	end

end
