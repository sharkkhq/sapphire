// std/crypto/sha3.asm — Layer 1: Portable FIPS 202 SHA-3, SHAKE, Ethereum Keccak-256 & NIST SP 800-185 KMAC
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`), --no-simd, pin-safe.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Structs
// ============================================================================

SHA3_224_DIGEST_SIZE = 28
SHA3_256_DIGEST_SIZE = 32
SHA3_384_DIGEST_SIZE = 48
SHA3_512_DIGEST_SIZE = 64

SHA3_224_RATE = 144
SHA3_256_RATE = 136
SHA3_384_RATE = 104
SHA3_512_RATE = 72
SHAKE128_RATE = 168
SHAKE256_RATE = 136

PAD_SHA3   = 0x06
PAD_KECCAK = 0x01
PAD_SHAKE  = 0x1F
PAD_CSHAKE = 0x04

struct Sha3State
	state:     u64[25]          // +0..199   1600-bit Keccak sponge state
	rate:      u32              // +200..203 sponge rate in bytes
	pos:       u32              // +204..207 current byte offset in rate block
	pad_byte:  u8               // +208      domain separation suffix
	squeezing: u8               // +209      0 = absorbing, 1 = squeezing
	_pad:      u8[6]            // +210..215 alignment padding
end
assert Sha3State.SIZE == 216
assert Sha3State.state == 0
assert Sha3State.rate == 200
assert Sha3State.pos == 204
assert Sha3State.pad_byte == 208
assert Sha3State.squeezing == 209

struct KmacParams, layout=c
	key:        u64             // +0   *const u8
	key_len:    u64             // +8   usize
	custom:     u64             // +16  *const u8
	custom_len: u64             // +24  usize
	msg:        u64             // +32  *const u8
	msg_len:    u64             // +40  usize
	out:        u64             // +48  *u8
	out_len:    u64             // +56  usize
end
assert KmacParams.SIZE == 64
assert KmacParams.key == 0
assert KmacParams.key_len == 8
assert KmacParams.custom == 16
assert KmacParams.custom_len == 24
assert KmacParams.msg == 32
assert KmacParams.msg_len == 40
assert KmacParams.out == 48
assert KmacParams.out_len == 56

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function keccak_f1600(state: *u64)
contract keccak_f1600
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _init_sponge
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_sha3_224(st: *Sha3State)
contract init_sha3_224
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init_sha3_256(st: *Sha3State)
contract init_sha3_256
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init_sha3_384(st: *Sha3State)
contract init_sha3_384
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init_sha3_512(st: *Sha3State)
contract init_sha3_512
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init_keccak_256(st: *Sha3State)
contract init_keccak_256
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init_shake128(st: *Sha3State)
contract init_shake128
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function init_shake256(st: *Sha3State)
contract init_shake256
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function absorb(st: *Sha3State, data: *const u8, len: usize)
contract absorb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function squeeze(st: *Sha3State, out: *u8, out_len: usize)
contract squeeze
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function finish(st: *Sha3State, out: *u8, out_len: usize)
contract finish
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract _oneshot
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// hydro: function sha3_224(data: *const u8, len: usize, out28: *u8)
contract sha3_224
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function sha3_256(data: *const u8, len: usize, out32: *u8)
contract sha3_256
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function sha3_384(data: *const u8, len: usize, out48: *u8)
contract sha3_384
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function sha3_512(data: *const u8, len: usize, out64: *u8)
contract sha3_512
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function keccak_256(data: *const u8, len: usize, out32: *u8)
contract keccak_256
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function shake128(data: *const u8, len: usize, out: *u8, out_len: usize)
contract shake128
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// hydro: function shake256(data: *const u8, len: usize, out: *u8, out_len: usize)
contract shake256
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract _absorb_left_encode
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

contract _absorb_right_encode
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

contract _kmac_core
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 896
	stack_net 0
end

// hydro: function kmac128(p: *const KmacParams)
contract kmac128
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// hydro: function kmac256(p: *const KmacParams)
contract kmac256
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

align 16
_keccak_rc:
	qword 0x0000000000000001, 0x0000000000008082
	qword 0x800000000000808a, 0x8000000080008000
	qword 0x000000000000808b, 0x0000000080000001
	qword 0x8000000080008081, 0x8000000000008009
	qword 0x000000000000008a, 0x0000000000000088
	qword 0x0000000080008009, 0x000000008000000a
	qword 0x000000008000808b, 0x800000000000008b
	qword 0x8000000000008089, 0x8000000000008003
	qword 0x8000000000008002, 0x8000000000000080
	qword 0x000000000000800a, 0x800000008000000a
	qword 0x8000000080008081, 0x8000000000008080
	qword 0x0000000080000001, 0x8000000080008008

	align 16
_kmac_n_encoded:
	byte 0x01, 0x20, 0x4b, 0x4d, 0x41, 0x43

	// keccak_f1600(arg0=u64[25]* state)
	align 16
keccak_f1600:
	do
		let st_in @ abi.arg0
		let src @ abi.s0, dst @ abi.s1, rc_p @ abi.s2, rnd @ abi.s3, l4 @ abi.s4
		let l0 @ abi.arg0, l1 @ abi.arg1, l2 @ abi.arg2, l3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: u64[25], d: u64[5]), align 16
			src := st_in
			addr_stack @dst, frame.tmp
			addr.near @rc_p, _keccak_rc

			rnd = 24
			while rnd ~= 0 do
				// --- Unrolled Theta: compute C0..C4 in l0..l4, D0..D4 in frame.d ---
				l0 = mem64[src + 0]
				t0 = mem64[src + 40]
				l0 ^= t0
				t0 = mem64[src + 80]
				l0 ^= t0
				t0 = mem64[src + 120]
				l0 ^= t0
				t0 = mem64[src + 160]
				l0 ^= t0

				l1 = mem64[src + 8]
				t0 = mem64[src + 48]
				l1 ^= t0
				t0 = mem64[src + 88]
				l1 ^= t0
				t0 = mem64[src + 128]
				l1 ^= t0
				t0 = mem64[src + 168]
				l1 ^= t0

				l2 = mem64[src + 16]
				t0 = mem64[src + 56]
				l2 ^= t0
				t0 = mem64[src + 96]
				l2 ^= t0
				t0 = mem64[src + 136]
				l2 ^= t0
				t0 = mem64[src + 176]
				l2 ^= t0

				l3 = mem64[src + 24]
				t0 = mem64[src + 64]
				l3 ^= t0
				t0 = mem64[src + 104]
				l3 ^= t0
				t0 = mem64[src + 144]
				l3 ^= t0
				t0 = mem64[src + 184]
				l3 ^= t0

				l4 = mem64[src + 32]
				t0 = mem64[src + 72]
				l4 ^= t0
				t0 = mem64[src + 112]
				l4 ^= t0
				t0 = mem64[src + 152]
				l4 ^= t0
				t0 = mem64[src + 192]
				l4 ^= t0

				t0 = rol64(l1, 1)
				t0 ^= l4
				mem64[stack + frame.d + 0] = t0

				t0 = rol64(l2, 1)
				t0 ^= l0
				mem64[stack + frame.d + 8] = t0

				t0 = rol64(l3, 1)
				t0 ^= l1
				mem64[stack + frame.d + 16] = t0

				t0 = rol64(l4, 1)
				t0 ^= l2
				mem64[stack + frame.d + 24] = t0

				t0 = rol64(l0, 1)
				t0 ^= l3
				mem64[stack + frame.d + 32] = t0

				// --- Fused Theta-XOR + Rho + Pi + Chi + Iota (Row Y=0) ---
				l0 = mem64[src + 0]
				t0 = mem64[stack + frame.d + 0]
				l0 ^= t0

				l1 = mem64[src + 48]
				t0 = mem64[stack + frame.d + 8]
				l1 ^= t0
				l1 = rol64(l1, 44)

				l2 = mem64[src + 96]
				t0 = mem64[stack + frame.d + 16]
				l2 ^= t0
				l2 = rol64(l2, 43)

				l3 = mem64[src + 144]
				t0 = mem64[stack + frame.d + 24]
				l3 ^= t0
				l3 = rol64(l3, 21)

				l4 = mem64[src + 192]
				t0 = mem64[stack + frame.d + 32]
				l4 ^= t0
				l4 = rol64(l4, 14)

				t0 := l1
				t0 = ~t0
				t0 &= l2
				t0 ^= l0
				t1 = mem64[rc_p]
				t0 ^= t1
				mem64[dst + 0] = t0

				t0 := l2
				t0 = ~t0
				t0 &= l3
				t0 ^= l1
				mem64[dst + 8] = t0

				t0 := l3
				t0 = ~t0
				t0 &= l4
				t0 ^= l2
				mem64[dst + 16] = t0

				t0 := l4
				t0 = ~t0
				t0 &= l0
				t0 ^= l3
				mem64[dst + 24] = t0

				t0 := l0
				t0 = ~t0
				t0 &= l1
				t0 ^= l4
				mem64[dst + 32] = t0

				// --- Row Y=1 ---
				l0 = mem64[src + 24]
				t0 = mem64[stack + frame.d + 24]
				l0 ^= t0
				l0 = rol64(l0, 28)

				l1 = mem64[src + 72]
				t0 = mem64[stack + frame.d + 32]
				l1 ^= t0
				l1 = rol64(l1, 20)

				l2 = mem64[src + 80]
				t0 = mem64[stack + frame.d + 0]
				l2 ^= t0
				l2 = rol64(l2, 3)

				l3 = mem64[src + 128]
				t0 = mem64[stack + frame.d + 8]
				l3 ^= t0
				l3 = rol64(l3, 45)

				l4 = mem64[src + 176]
				t0 = mem64[stack + frame.d + 16]
				l4 ^= t0
				l4 = rol64(l4, 61)

				t0 := l1
				t0 = ~t0
				t0 &= l2
				t0 ^= l0
				mem64[dst + 40] = t0

				t0 := l2
				t0 = ~t0
				t0 &= l3
				t0 ^= l1
				mem64[dst + 48] = t0

				t0 := l3
				t0 = ~t0
				t0 &= l4
				t0 ^= l2
				mem64[dst + 56] = t0

				t0 := l4
				t0 = ~t0
				t0 &= l0
				t0 ^= l3
				mem64[dst + 64] = t0

				t0 := l0
				t0 = ~t0
				t0 &= l1
				t0 ^= l4
				mem64[dst + 72] = t0

				// --- Row Y=2 ---
				l0 = mem64[src + 8]
				t0 = mem64[stack + frame.d + 8]
				l0 ^= t0
				l0 = rol64(l0, 1)

				l1 = mem64[src + 56]
				t0 = mem64[stack + frame.d + 16]
				l1 ^= t0
				l1 = rol64(l1, 6)

				l2 = mem64[src + 104]
				t0 = mem64[stack + frame.d + 24]
				l2 ^= t0
				l2 = rol64(l2, 25)

				l3 = mem64[src + 152]
				t0 = mem64[stack + frame.d + 32]
				l3 ^= t0
				l3 = rol64(l3, 8)

				l4 = mem64[src + 160]
				t0 = mem64[stack + frame.d + 0]
				l4 ^= t0
				l4 = rol64(l4, 18)

				t0 := l1
				t0 = ~t0
				t0 &= l2
				t0 ^= l0
				mem64[dst + 80] = t0

				t0 := l2
				t0 = ~t0
				t0 &= l3
				t0 ^= l1
				mem64[dst + 88] = t0

				t0 := l3
				t0 = ~t0
				t0 &= l4
				t0 ^= l2
				mem64[dst + 96] = t0

				t0 := l4
				t0 = ~t0
				t0 &= l0
				t0 ^= l3
				mem64[dst + 104] = t0

				t0 := l0
				t0 = ~t0
				t0 &= l1
				t0 ^= l4
				mem64[dst + 112] = t0

				// --- Row Y=3 ---
				l0 = mem64[src + 32]
				t0 = mem64[stack + frame.d + 32]
				l0 ^= t0
				l0 = rol64(l0, 27)

				l1 = mem64[src + 40]
				t0 = mem64[stack + frame.d + 0]
				l1 ^= t0
				l1 = rol64(l1, 36)

				l2 = mem64[src + 88]
				t0 = mem64[stack + frame.d + 8]
				l2 ^= t0
				l2 = rol64(l2, 10)

				l3 = mem64[src + 136]
				t0 = mem64[stack + frame.d + 16]
				l3 ^= t0
				l3 = rol64(l3, 15)

				l4 = mem64[src + 184]
				t0 = mem64[stack + frame.d + 24]
				l4 ^= t0
				l4 = rol64(l4, 56)

				t0 := l1
				t0 = ~t0
				t0 &= l2
				t0 ^= l0
				mem64[dst + 120] = t0

				t0 := l2
				t0 = ~t0
				t0 &= l3
				t0 ^= l1
				mem64[dst + 128] = t0

				t0 := l3
				t0 = ~t0
				t0 &= l4
				t0 ^= l2
				mem64[dst + 136] = t0

				t0 := l4
				t0 = ~t0
				t0 &= l0
				t0 ^= l3
				mem64[dst + 144] = t0

				t0 := l0
				t0 = ~t0
				t0 &= l1
				t0 ^= l4
				mem64[dst + 152] = t0

				// --- Row Y=4 ---
				l0 = mem64[src + 16]
				t0 = mem64[stack + frame.d + 16]
				l0 ^= t0
				l0 = rol64(l0, 62)

				l1 = mem64[src + 64]
				t0 = mem64[stack + frame.d + 24]
				l1 ^= t0
				l1 = rol64(l1, 55)

				l2 = mem64[src + 112]
				t0 = mem64[stack + frame.d + 32]
				l2 ^= t0
				l2 = rol64(l2, 39)

				l3 = mem64[src + 120]
				t0 = mem64[stack + frame.d + 0]
				l3 ^= t0
				l3 = rol64(l3, 41)

				l4 = mem64[src + 168]
				t0 = mem64[stack + frame.d + 8]
				l4 ^= t0
				l4 = rol64(l4, 2)

				t0 := l1
				t0 = ~t0
				t0 &= l2
				t0 ^= l0
				mem64[dst + 160] = t0

				t0 := l2
				t0 = ~t0
				t0 &= l3
				t0 ^= l1
				mem64[dst + 168] = t0

				t0 := l3
				t0 = ~t0
				t0 &= l4
				t0 ^= l2
				mem64[dst + 176] = t0

				t0 := l4
				t0 = ~t0
				t0 &= l0
				t0 ^= l3
				mem64[dst + 184] = t0

				t0 := l0
				t0 = ~t0
				t0 &= l1
				t0 ^= l4
				mem64[dst + 192] = t0

				// Swap src <-> dst (24 is even, so final output lands in caller's state)
				t0 := src
				src := dst
				dst := t0
				rc_p += 8
				rnd -= 1
			end

			// Scrub scratch locals (tmp[25] + d[5])
			t0 = 0
			mem64[stack + frame.d + 0] = t0
			mem64[stack + frame.d + 8] = t0
			mem64[stack + frame.d + 16] = t0
			mem64[stack + frame.d + 24] = t0
			mem64[stack + frame.d + 32] = t0
			l0 = 0
			while l0 <u 200 do
				mem64[dst + l0] = t0
				l0 += 8
			end
		end
		ret
	end

// _init_sponge(arg0=Sha3State*, arg1=rate, arg2=pad_byte)
align 16
_init_sponge:
	do
		let st @ abi.arg0, rate_in @ abi.arg1, pad_in @ abi.arg2
		let i @ abi.t0, z @ abi.t1

		if st == 0 then
			ret
		end
		z = 0
		i = 0
		while i <u 25 do
			mem64[st + i * 8] = z
			i += 1
		end
		mem32[st + Sha3State.rate] = rate_in
		mem32[st + Sha3State.pos] = z
		mem8[st + Sha3State.pad_byte] = pad_in
		mem8[st + Sha3State.squeezing] = z
		ret
	end

align 16
init_sha3_224:
	do
		let st @ abi.arg0, r @ abi.arg1, p @ abi.arg2
		frame save abi.lr, align 16
			r = SHA3_224_RATE
			p = PAD_SHA3
			invoke _init_sponge
		end
		ret
	end

align 16
init_sha3_256:
	do
		let st @ abi.arg0, r @ abi.arg1, p @ abi.arg2
		frame save abi.lr, align 16
			r = SHA3_256_RATE
			p = PAD_SHA3
			invoke _init_sponge
		end
		ret
	end

align 16
init_sha3_384:
	do
		let st @ abi.arg0, r @ abi.arg1, p @ abi.arg2
		frame save abi.lr, align 16
			r = SHA3_384_RATE
			p = PAD_SHA3
			invoke _init_sponge
		end
		ret
	end

align 16
init_sha3_512:
	do
		let st @ abi.arg0, r @ abi.arg1, p @ abi.arg2
		frame save abi.lr, align 16
			r = SHA3_512_RATE
			p = PAD_SHA3
			invoke _init_sponge
		end
		ret
	end

align 16
init_keccak_256:
	do
		let st @ abi.arg0, r @ abi.arg1, p @ abi.arg2
		frame save abi.lr, align 16
			r = SHA3_256_RATE
			p = PAD_KECCAK
			invoke _init_sponge
		end
		ret
	end

align 16
init_shake128:
	do
		let st @ abi.arg0, r @ abi.arg1, p @ abi.arg2
		frame save abi.lr, align 16
			r = SHAKE128_RATE
			p = PAD_SHAKE
			invoke _init_sponge
		end
		ret
	end

align 16
init_shake256:
	do
		let st @ abi.arg0, r @ abi.arg1, p @ abi.arg2
		frame save abi.lr, align 16
			r = SHAKE256_RATE
			p = PAD_SHAKE
			invoke _init_sponge
		end
		ret
	end

// absorb(arg0=Sha3State*, arg1=const u8*, arg2=usize len)
align 16
absorb:
	do
		let st_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let st @ abi.s0, dp @ abi.s1, rem @ abi.s2, pos @ abi.s3, rate @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1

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
			rate = mem32[st + Sha3State.rate]
			pos = mem32[st + Sha3State.pos]

			if pos ~= 0 then
				while rem ~= 0 do
					t0 = mem8[dp]
					t1 = mem8[st + pos]
					t1 ^= t0
					mem8[st + pos] = t1
					dp += 1
					rem -= 1
					pos += 1
					if pos == rate then
						a0 := st
						invoke keccak_f1600
						pos = 0
						break
					end
				end
			end

			while rem >=u rate do
				a1 = 0
				while a1 <u rate do
					t0 = mem64[dp + a1]
					t1 = mem64[st + a1]
					t1 ^= t0
					mem64[st + a1] = t1
					a1 += 8
				end
				dp += rate
				rem -= rate
				a0 := st
				invoke keccak_f1600
			end

			while rem ~= 0 do
				t0 = mem8[dp]
				t1 = mem8[st + pos]
				t1 ^= t0
				mem8[st + pos] = t1
				dp += 1
				rem -= 1
				pos += 1
			end
			mem32[st + Sha3State.pos] = pos
		end
		ret
	end

// squeeze(arg0=Sha3State*, arg1=u8* out, arg2=usize out_len)
align 16
squeeze:
	do
		let st_in @ abi.arg0, out_in @ abi.arg1, len_in @ abi.arg2
		let st @ abi.s0, op @ abi.s1, rem @ abi.s2, pos @ abi.s3, rate @ abi.s4
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1

		if st_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st := st_in
			op := out_in
			rem := len_in
			rate = mem32[st + Sha3State.rate]
			pos = mem32[st + Sha3State.pos]

			t0 = mem8[st + Sha3State.squeezing]
			if t0 == 0 then
				t0 = mem8[st + Sha3State.pad_byte]
				t1 = mem8[st + pos]
				t1 ^= t0
				mem8[st + pos] = t1

				t0 = rate
				t0 -= 1
				t1 = mem8[st + t0]
				t1 ^= 0x80
				mem8[st + t0] = t1

				a0 := st
				invoke keccak_f1600
				pos = 0
				t0 = 1
				mem8[st + Sha3State.squeezing] = t0
			end

			if op ~= 0 then
				while rem ~= 0 do
					if pos == rate then
						a0 := st
						invoke keccak_f1600
						pos = 0
					end
					t0 = mem8[st + pos]
					mem8[op] = t0
					op += 1
					rem -= 1
					pos += 1
				end
			end
			mem32[st + Sha3State.pos] = pos
		end
		ret
	end

// finish(arg0=Sha3State*, arg1=u8* out, arg2=usize out_len)
align 16
finish:
	do
		frame save abi.lr, align 16
			invoke squeeze
		end
		ret
	end

// _oneshot(arg0=data, arg1=len, arg2=out, arg3=packed(rate | (out_len<<8) | (is_keccak<<15)))
align 16
_oneshot:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, spec_in @ abi.arg3
		let st_p @ abi.s0, dp @ abi.s1, dlen @ abi.s2, op @ abi.s3, spec @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u8[Sha3State.SIZE]), align 16
			dp := data_in
			dlen := len_in
			op := out_in
			spec := spec_in
			addr_stack @st_p, frame.st

			a0 := st_p
			a1 := spec
			a1 &= 0xFF
			a2 := spec
			a2 >>= 15
			if a2 ~= 0 then
				a2 = PAD_KECCAK
			else
				a2 = PAD_SHA3
			end
			invoke _init_sponge

			a0 := st_p
			a1 := dp
			a2 := dlen
			invoke absorb

			a0 := st_p
			a1 := op
			a2 := spec
			a2 >>= 8
			a2 &= 0x7F
			invoke squeeze

			// Scrub sponge state on stack
			t0 = 0
			a0 = 0
			while a0 <u Sha3State.SIZE do
				mem64[st_p + a0] = t0
				a0 += 8
			end
		end
		ret
	end

align 16
sha3_224:
	do
		let spec @ abi.arg3
		frame save abi.lr, align 16
			spec = SHA3_224_RATE | (SHA3_224_DIGEST_SIZE << 8)
			invoke _oneshot
		end
		ret
	end

align 16
sha3_256:
	do
		let spec @ abi.arg3
		frame save abi.lr, align 16
			spec = SHA3_256_RATE | (SHA3_256_DIGEST_SIZE << 8)
			invoke _oneshot
		end
		ret
	end

align 16
sha3_384:
	do
		let spec @ abi.arg3
		frame save abi.lr, align 16
			spec = SHA3_384_RATE | (SHA3_384_DIGEST_SIZE << 8)
			invoke _oneshot
		end
		ret
	end

align 16
sha3_512:
	do
		let spec @ abi.arg3
		frame save abi.lr, align 16
			spec = SHA3_512_RATE | (SHA3_512_DIGEST_SIZE << 8)
			invoke _oneshot
		end
		ret
	end

align 16
keccak_256:
	do
		let spec @ abi.arg3
		frame save abi.lr, align 16
			spec = SHA3_256_RATE | (SHA3_256_DIGEST_SIZE << 8) | (1 << 15)
			invoke _oneshot
		end
		ret
	end

// shake128(arg0=data, arg1=len, arg2=out, arg3=out_len)
align 16
shake128:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, olen_in @ abi.arg3
		let st_p @ abi.s0, dp @ abi.s1, dlen @ abi.s2, op @ abi.s3, olen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u8[Sha3State.SIZE]), align 16
			dp := data_in
			dlen := len_in
			op := out_in
			olen := olen_in
			addr_stack @st_p, frame.st

			a0 := st_p
			a1 = SHAKE128_RATE
			a2 = PAD_SHAKE
			invoke _init_sponge

			a0 := st_p
			a1 := dp
			a2 := dlen
			invoke absorb

			a0 := st_p
			a1 := op
			a2 := olen
			invoke squeeze

			// Scrub sponge state on stack
			t0 = 0
			a0 = 0
			while a0 <u Sha3State.SIZE do
				mem64[st_p + a0] = t0
				a0 += 8
			end
		end
		ret
	end

// shake256(arg0=data, arg1=len, arg2=out, arg3=out_len)
align 16
shake256:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, olen_in @ abi.arg3
		let st_p @ abi.s0, dp @ abi.s1, dlen @ abi.s2, op @ abi.s3, olen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u8[Sha3State.SIZE]), align 16
			dp := data_in
			dlen := len_in
			op := out_in
			olen := olen_in
			addr_stack @st_p, frame.st

			a0 := st_p
			a1 = SHAKE256_RATE
			a2 = PAD_SHAKE
			invoke _init_sponge

			a0 := st_p
			a1 := dp
			a2 := dlen
			invoke absorb

			a0 := st_p
			a1 := op
			a2 := olen
			invoke squeeze

			// Scrub sponge state on stack
			t0 = 0
			a0 = 0
			while a0 <u Sha3State.SIZE do
				mem64[st_p + a0] = t0
				a0 += 8
			end
		end
		ret
	end

// _absorb_left_encode(arg0=Sha3State*, arg1=u64 val)
// NIST SP 800-185 Section 2.3.1 left_encode(x)
align 16
_absorb_left_encode:
	do
		let st_in @ abi.arg0, val_in @ abi.arg1
		let st @ abi.s0, enc_p @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, locals(enc: u8[16]), align 16
			st := st_in
			addr_stack @enc_p, frame.enc

			// Count bytes n (1..8) needed to represent val_in in big-endian
			t0 := val_in
			a2 = 1
			t0 >>= 8
			while t0 ~= 0 do
				a2 += 1
				t0 >>= 8
			end

			mem8[enc_p] = a2
			t0 := val_in
			t1 := a2
			while t1 ~= 0 do
				mem8[enc_p + t1] = t0
				t0 >>= 8
				t1 -= 1
			end

			a0 := st
			a1 := enc_p
			a2 += 1
			invoke absorb
		end
		ret
	end

// _absorb_right_encode(arg0=Sha3State*, arg1=u64 val)
// NIST SP 800-185 Section 2.3.1 right_encode(x)
align 16
_absorb_right_encode:
	do
		let st_in @ abi.arg0, val_in @ abi.arg1
		let st @ abi.s0, enc_p @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, locals(enc: u8[16]), align 16
			st := st_in
			addr_stack @enc_p, frame.enc

			t0 := val_in
			a2 = 1
			t0 >>= 8
			while t0 ~= 0 do
				a2 += 1
				t0 >>= 8
			end

			mem8[enc_p + a2] = a2
			t0 := val_in
			t1 := a2
			while t1 ~= 0 do
				t1 -= 1
				mem8[enc_p + t1] = t0
				t0 >>= 8
			end

			a0 := st
			a1 := enc_p
			a2 += 1
			invoke absorb
		end
		ret
	end

// _kmac_core(arg0=const KmacParams*, arg1=rate (168 or 136))
align 16
_kmac_core:
	do
		let p_in @ abi.arg0, rate_in @ abi.arg1
		let kp @ abi.s0, rate @ abi.s1, st_p @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		if p_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(st: u8[Sha3State.SIZE]), align 16
			kp := p_in
			rate := rate_in
			addr_stack @st_p, frame.st

			// 1. Init cSHAKE sponge with domain pad 0x04
			a0 := st_p
			a1 := rate
			a2 = PAD_CSHAKE
			invoke _init_sponge

			// 2. bytepad(encode_string("KMAC") || encode_string(S), rate)
			a0 := st_p
			a1 := rate
			invoke _absorb_left_encode

			a0 := st_p
			addr.near @a1, _kmac_n_encoded
			a2 = 6
			invoke absorb

			a0 := st_p
			a1 = mem64[kp + KmacParams.custom_len]
			a1 <<= 3
			invoke _absorb_left_encode

			a0 := st_p
			a1 = mem64[kp + KmacParams.custom]
			a2 = mem64[kp + KmacParams.custom_len]
			invoke absorb

			// Pad to rate boundary
			t0 = mem32[st_p + Sha3State.pos]
			if t0 ~= 0 then
				a0 := st_p
				invoke keccak_f1600
				t0 = 0
				mem32[st_p + Sha3State.pos] = t0
			end

			// 3. bytepad(encode_string(K), rate)
			a0 := st_p
			a1 := rate
			invoke _absorb_left_encode

			a0 := st_p
			a1 = mem64[kp + KmacParams.key_len]
			a1 <<= 3
			invoke _absorb_left_encode

			a0 := st_p
			a1 = mem64[kp + KmacParams.key]
			a2 = mem64[kp + KmacParams.key_len]
			invoke absorb

			t0 = mem32[st_p + Sha3State.pos]
			if t0 ~= 0 then
				a0 := st_p
				invoke keccak_f1600
				t0 = 0
				mem32[st_p + Sha3State.pos] = t0
			end

			// 4. Absorb X || right_encode(L_bits)
			a0 := st_p
			a1 = mem64[kp + KmacParams.msg]
			a2 = mem64[kp + KmacParams.msg_len]
			invoke absorb

			a0 := st_p
			a1 = mem64[kp + KmacParams.out_len]
			a1 <<= 3
			invoke _absorb_right_encode

			// 5. Squeeze out_len bytes
			a0 := st_p
			a1 = mem64[kp + KmacParams.out]
			a2 = mem64[kp + KmacParams.out_len]
			invoke squeeze

			// Scrub sponge state on stack
			t0 = 0
			a0 = 0
			while a0 <u Sha3State.SIZE do
				mem64[st_p + a0] = t0
				a0 += 8
			end
		end
		ret
	end

// kmac128(arg0=const KmacParams*)
align 16
kmac128:
	do
		let rate @ abi.arg1
		frame save abi.lr, align 16
			rate = SHAKE128_RATE
			invoke _kmac_core
		end
		ret
	end

// kmac256(arg0=const KmacParams*)
align 16
kmac256:
	do
		let rate @ abi.arg1
		frame save abi.lr, align 16
			rate = SHAKE256_RATE
			invoke _kmac_core
		end
		ret
	end

end
