// std/crypto/bcrypt.asm — Layer 1: Provos-Mazières Bcrypt ($2b$ / $2a$ / $2y$)
// Dependencies: std/crypto/legacy/blowfish.asm, std/crypto/ct.asm
// Freestanding, zero OS/syscalls, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args), --no-simd.
// Regions: rodata, text

module_version 1, 0, 0

import "std/crypto/legacy/blowfish.asm" as blowfish
import "std/crypto/ct.asm" as ct

MIN_COST = 4
MAX_COST = 31
SALT_SIZE = 16
RAW_HASH_SIZE = 24
MCF_HASH_BYTES = 23
MCF_SIZE = 60
MAX_PASSWORD_SIZE = 72

struct BcryptParams, layout=c
	password: ptr
	password_len: usize
	salt16: ptr
	cost: u32
	_pad: u32
	out60: ptr
end
assert BcryptParams.SIZE == 40
assert BcryptParams.password == 0
assert BcryptParams.password_len == 8
assert BcryptParams.salt16 == 16
assert BcryptParams.cost == 24
assert BcryptParams._pad == 28
assert BcryptParams.out60 == 32

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function b64_encode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract b64_encode
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function b64_decode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract b64_decode
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function hash_raw(p: *const BcryptParams, out24: *u8): bool
contract hash_raw
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 4736
	stack_net 0
end

// hydro: function hash_mcf(p: *const BcryptParams): bool
contract hash_mcf
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 4864
	stack_net 0
end

// hydro: function verify_mcf(password: *const u8, password_len: usize, mcf60: *const u8, mcf_len: usize): bool
contract verify_mcf
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 4992
	stack_net 0
end

contract _hash_raw_core
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// ============================================================================
// Read-Only Constants (Magic Plaintext & Bcrypt Custom Base64 Tables)
// ============================================================================

region rodata, align=16

_magic:
	byte "OrpheanBeholderScryDoubt"
	assert $ - _magic == 24

_b64_enc:
	byte "./ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
	assert $ - _b64_enc == 64

_b64_dec:
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00, 0x01
	byte 0x36, 0x37, 0x38, 0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f, 0x10
	byte 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a
	byte 0x2b, 0x2c, 0x2d, 0x2e, 0x2f, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
	assert $ - _b64_dec == 256

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// b64_encode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
align 16
b64_encode:
	do
		let in_src @ abi.arg0, in_len @ abi.arg1, in_dst @ abi.arg2, in_cap @ abi.arg3
		let src_p @ abi.s0, dst_p @ abi.s1, rem @ abi.s2, out_n @ abi.s3, tbl @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cap_v: u64, b0_v: u64, b1_v: u64, b2_v: u64), align 16
			if in_len == 0 then
				rv0 = 0
				rv1 = 1
			else
				if in_src == 0 then
					rv0 = 0
					rv1 = 0
				else
					if in_dst == 0 then
						rv0 = 0
						rv1 = 0
					else
						src_p = in_src
						rem = in_len
						dst_p = in_dst
						mem64[stack + frame.cap_v] = in_cap
						out_n = 0
						addr.near @tbl, _b64_enc

						rv1 = 1
						while rem >=u 3 do
							t0 = out_n
							t0 += 4
							t1 = mem64[stack + frame.cap_v]
							if t0 >u t1 then
								rv1 = 0
								break
							end

							t0 = mem8[src_p + 0]
							mem64[stack + frame.b0_v] = t0
							t0 = mem8[src_p + 1]
							mem64[stack + frame.b1_v] = t0
							t0 = mem8[src_p + 2]
							mem64[stack + frame.b2_v] = t0

							// c0 = b0 >> 2
							t0 = mem64[stack + frame.b0_v]
							t0 >>= 2
							t0 = mem8[tbl + t0]
							mem8[dst_p + out_n] = t0
							out_n += 1

							// c1 = ((b0 & 3) << 4) | (b1 >> 4)
							t0 = mem64[stack + frame.b0_v]
							t0 &= 3
							t0 <<= 4
							t1 = mem64[stack + frame.b1_v]
							t1 >>= 4
							t0 |= t1
							t0 = mem8[tbl + t0]
							mem8[dst_p + out_n] = t0
							out_n += 1

							// c2 = ((b1 & 0x0f) << 2) | (b2 >> 6)
							t0 = mem64[stack + frame.b1_v]
							t0 &= 15
							t0 <<= 2
							t1 = mem64[stack + frame.b2_v]
							t1 >>= 6
							t0 |= t1
							t0 = mem8[tbl + t0]
							mem8[dst_p + out_n] = t0
							out_n += 1

							// c3 = b2 & 0x3f
							t0 = mem64[stack + frame.b2_v]
							t0 &= 63
							t0 = mem8[tbl + t0]
							mem8[dst_p + out_n] = t0
							out_n += 1

							src_p += 3
							rem -= 3
						end

						if rv1 == 1 then
							if rem == 1 then
								t0 = out_n
								t0 += 2
								t1 = mem64[stack + frame.cap_v]
								if t0 >u t1 then
									rv1 = 0
								else
									t0 = mem8[src_p + 0]
									mem64[stack + frame.b0_v] = t0

									t0 >>= 2
									t0 = mem8[tbl + t0]
									mem8[dst_p + out_n] = t0
									out_n += 1

									t0 = mem64[stack + frame.b0_v]
									t0 &= 3
									t0 <<= 4
									t0 = mem8[tbl + t0]
									mem8[dst_p + out_n] = t0
									out_n += 1
								end
							else
								if rem == 2 then
									t0 = out_n
									t0 += 3
									t1 = mem64[stack + frame.cap_v]
									if t0 >u t1 then
										rv1 = 0
									else
										t0 = mem8[src_p + 0]
										mem64[stack + frame.b0_v] = t0
										t0 = mem8[src_p + 1]
										mem64[stack + frame.b1_v] = t0

										t0 = mem64[stack + frame.b0_v]
										t0 >>= 2
										t0 = mem8[tbl + t0]
										mem8[dst_p + out_n] = t0
										out_n += 1

										t0 = mem64[stack + frame.b0_v]
										t0 &= 3
										t0 <<= 4
										t1 = mem64[stack + frame.b1_v]
										t1 >>= 4
										t0 |= t1
										t0 = mem8[tbl + t0]
										mem8[dst_p + out_n] = t0
										out_n += 1

										t0 = mem64[stack + frame.b1_v]
										t0 &= 15
										t0 <<= 2
										t0 = mem8[tbl + t0]
										mem8[dst_p + out_n] = t0
										out_n += 1
									end
								end
							end
						end

						if rv1 == 1 then
							rv0 = out_n
						else
							rv0 = 0
						end
					end
				end
			end
		end
		ret
	end

// b64_decode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
align 16
b64_decode:
	do
		let in_src @ abi.arg0, in_len @ abi.arg1, in_dst @ abi.arg2, in_cap @ abi.arg3
		let src_p @ abi.s0, dst_p @ abi.s1, rem @ abi.s2, out_n @ abi.s3, tbl @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0_v: u64, v1_v: u64, v2_v: u64, v3_v: u64), align 16
			if in_len == 0 then
				rv0 = 0
				rv1 = 1
			else
				t0 = in_len
				t0 &= 3
				if t0 == 1 then
					rv0 = 0
					rv1 = 0
				else
					// out_len = (in_len >> 2) * 3 + (rem ? rem - 1 : 0)
					t1 = in_len
					t1 >>= 2
					out_n = t1
					t1 <<= 1
					out_n += t1
					if t0 ~= 0 then
						t0 -= 1
						out_n += t0
					end

					if out_n >u in_cap then
						rv0 = 0
						rv1 = 0
					else
						if in_src == 0 then
							rv0 = 0
							rv1 = 0
						else
							if in_dst == 0 then
								rv0 = 0
								rv1 = 0
							else
								src_p = in_src
								rem = in_len
								dst_p = in_dst
								out_n = 0
								addr.near @tbl, _b64_dec

								rv1 = 1
								while rem >=u 4 do
									t0 = mem8[src_p + 0]
									t0 = mem8[tbl + t0]
									mem64[stack + frame.v0_v] = t0
									t1 = t0

									t0 = mem8[src_p + 1]
									t0 = mem8[tbl + t0]
									mem64[stack + frame.v1_v] = t0
									t1 |= t0

									t0 = mem8[src_p + 2]
									t0 = mem8[tbl + t0]
									mem64[stack + frame.v2_v] = t0
									t1 |= t0

									t0 = mem8[src_p + 3]
									t0 = mem8[tbl + t0]
									mem64[stack + frame.v3_v] = t0
									t1 |= t0

									if t1 >=u 64 then
										rv1 = 0
										break
									end

									// b0 = (v0 << 2) | (v1 >> 4)
									t0 = mem64[stack + frame.v0_v]
									t0 <<= 2
									t1 = mem64[stack + frame.v1_v]
									t1 >>= 4
									t0 |= t1
									mem8[dst_p + out_n] = t0
									out_n += 1

									// b1 = ((v1 & 0x0f) << 4) | (v2 >> 2)
									t0 = mem64[stack + frame.v1_v]
									t0 &= 15
									t0 <<= 4
									t1 = mem64[stack + frame.v2_v]
									t1 >>= 2
									t0 |= t1
									mem8[dst_p + out_n] = t0
									out_n += 1

									// b2 = ((v2 & 3) << 6) | v3
									t0 = mem64[stack + frame.v2_v]
									t0 &= 3
									t0 <<= 6
									t1 = mem64[stack + frame.v3_v]
									t0 |= t1
									mem8[dst_p + out_n] = t0
									out_n += 1

									src_p += 4
									rem -= 4
								end

								if rv1 == 1 then
									if rem == 2 then
										t0 = mem8[src_p + 0]
										t0 = mem8[tbl + t0]
										mem64[stack + frame.v0_v] = t0
										t1 = t0

										t0 = mem8[src_p + 1]
										t0 = mem8[tbl + t0]
										mem64[stack + frame.v1_v] = t0
										t1 |= t0

										if t1 >=u 64 then
											rv1 = 0
										else
											t0 = mem64[stack + frame.v0_v]
											t0 <<= 2
											t1 = mem64[stack + frame.v1_v]
											t1 >>= 4
											t0 |= t1
											mem8[dst_p + out_n] = t0
											out_n += 1
										end
									else
										if rem == 3 then
											t0 = mem8[src_p + 0]
											t0 = mem8[tbl + t0]
											mem64[stack + frame.v0_v] = t0
											t1 = t0

											t0 = mem8[src_p + 1]
											t0 = mem8[tbl + t0]
											mem64[stack + frame.v1_v] = t0
											t1 |= t0

											t0 = mem8[src_p + 2]
											t0 = mem8[tbl + t0]
											mem64[stack + frame.v2_v] = t0
											t1 |= t0

											if t1 >=u 64 then
												rv1 = 0
											else
												t0 = mem64[stack + frame.v0_v]
												t0 <<= 2
												t1 = mem64[stack + frame.v1_v]
												t1 >>= 4
												t0 |= t1
												mem8[dst_p + out_n] = t0
												out_n += 1

												t0 = mem64[stack + frame.v1_v]
												t0 &= 15
												t0 <<= 4
												t1 = mem64[stack + frame.v2_v]
												t1 >>= 2
												t0 |= t1
												mem8[dst_p + out_n] = t0
												out_n += 1
											end
										end
									end
								end

								if rv1 == 1 then
									rv0 = out_n
								else
									rv0 = 0
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// _hash_raw_core(p: *const BcryptParams, out24: *u8, bf: *blowfish.BlowfishKey): bool
align 16
_hash_raw_core:
	do
		let in_p @ abi.arg0, in_out @ abi.arg1, in_bf @ abi.arg2
		let p_reg @ abi.s0, out_p @ abi.s1, salt_p @ abi.s2, klen @ abi.s3, rounds @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bf_p: u64, keybuf: u8[72], ctext: u8[24]), align 16
			p_reg = in_p
			out_p = in_out
			mem64[stack + frame.bf_p] = in_bf

			// Validate cost in 4..31
			t0 = mem32[p_reg + BcryptParams.cost]
			if t0 <u MIN_COST then
				rv = 0
			else
				if t0 >u MAX_COST then
					rv = 0
				else
					salt_p = mem64[p_reg + BcryptParams.salt16]
					if salt_p == 0 then
						rv = 0
					else
						t1 = mem64[p_reg + BcryptParams.password]
						klen = mem64[p_reg + BcryptParams.password_len]
						if klen ~= 0 then
							if t1 == 0 then
								rv = 0
							else
								rv = 1
							end
						else
							rv = 1
						end

						if rv == 1 then
							// Compute rounds = 1 << cost
							rounds = 1
							while t0 >u 0 do
								rounds <<= 1
								t0 -= 1
							end

							// Prepare password in keybuf[0..71] (truncate to 72, NUL-terminate if < 72)
							if klen >u MAX_PASSWORD_SIZE then
								klen = MAX_PASSWORD_SIZE
							end
							addr_stack @a0, frame.keybuf
							t0 = 0
							while t0 <u klen do
								a1 = mem8[t1 + t0]
								mem8[a0 + t0] = a1
								t0 += 1
							end
							if klen <u MAX_PASSWORD_SIZE then
								a1 = 0
								mem8[a0 + klen] = a1
								klen += 1
							end

							// Eksblowfish initial state: pi + cyclic password + alternating salt
							a0 = mem64[stack + frame.bf_p]
							addr_stack @a1, frame.keybuf
							a2 = klen
							a3 = salt_p
							invoke blowfish.eks_init

							// 2^cost rounds of ExpandKey(0, key) then ExpandKey(0, salt)
							while rounds >u 0 do
								a0 = mem64[stack + frame.bf_p]
								addr_stack @a1, frame.keybuf
								a2 = klen
								invoke blowfish.eks_expand_key

								a0 = mem64[stack + frame.bf_p]
								a1 = salt_p
								a2 = SALT_SIZE
								invoke blowfish.eks_expand_key

								rounds -= 1
							end

							// Copy 24-byte magic string "OrpheanBeholderScryDoubt" into ctext
							addr.near @a0, _magic
							addr_stack @a1, frame.ctext
							t0 = 0
							while t0 <u RAW_HASH_SIZE do
								t1 = mem8[a0 + t0]
								mem8[a1 + t0] = t1
								t0 += 1
							end

							// 64 rounds of Blowfish ECB encryption over the 3 8-byte blocks
							rounds = 64
							while rounds >u 0 do
								a0 = mem64[stack + frame.bf_p]
								addr_stack @a1, frame.ctext
								a2 = a1
								invoke blowfish.encrypt_block

								a0 = mem64[stack + frame.bf_p]
								addr_stack @a1, frame.ctext
								a1 += 8
								a2 = a1
								invoke blowfish.encrypt_block

								a0 = mem64[stack + frame.bf_p]
								addr_stack @a1, frame.ctext
								a1 += 16
								a2 = a1
								invoke blowfish.encrypt_block

								rounds -= 1
							end

							// Copy 24-byte ciphertext to out24
							addr_stack @a0, frame.ctext
							t0 = 0
							while t0 <u RAW_HASH_SIZE do
								t1 = mem8[a0 + t0]
								mem8[out_p + t0] = t1
								t0 += 1
							end

							// Zero sensitive stack state via ct.memzero
							a0 = mem64[stack + frame.bf_p]
							a1 = blowfish.BlowfishKey.SIZE
							invoke ct.memzero

							addr_stack @a0, frame.keybuf
							a1 = MAX_PASSWORD_SIZE
							invoke ct.memzero

							addr_stack @a0, frame.ctext
							a1 = RAW_HASH_SIZE
							invoke ct.memzero

							rv = 1
						end
					end
				end
			end
		end
		ret
	end

// hash_raw(p: *const BcryptParams, out24: *u8): bool
align 16
hash_raw:
	if_abi win64_x64
		test rcx, rcx
		jz .fail
		test rdx, rdx
		jz .fail
		mov rax, rsp
		xor r9d, r9d
		sub rax, 4096
		or [rax], r9
		sub rsp, 4216
		lea r8, [rsp + 32]
		call _hash_raw_core
		add rsp, 4216
		ret
	.fail:
		xor eax, eax
		ret
	else
		if_arch x86
			test rdi, rdi
			jz .fail
			test rsi, rsi
			jz .fail
			sub rsp, 4184
			mov rdx, rsp
			call _hash_raw_core
			add rsp, 4184
			ret
		.fail:
			xor eax, eax
			ret
		else
			cbz x0, .fail
			cbz x1, .fail
			mov x9, sp
			sub x9, x9, #4096
			ldr xzr, [x9]
			sub sp, sp, #2096
			sub sp, sp, #2096
			str x30, [sp]
			add x2, sp, #16
			bl _hash_raw_core
			ldr x30, [sp]
			add sp, sp, #2096
			add sp, sp, #2096
			ret
		.fail:
			mov x0, #0
			ret
		end
	end

	// hash_mcf(p: *const BcryptParams): bool
	align 16
hash_mcf:
	do
		let in_p @ abi.arg0
		let p_reg @ abi.s0, out_p @ abi.s1, cost_v @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		if in_p == 0 then
			rv0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(raw24: u8[24]), align 16
			p_reg = in_p
			out_p = mem64[p_reg + BcryptParams.out60]
			if out_p == 0 then
				rv0 = 0
			else
				a0 = p_reg
				addr_stack @a1, frame.raw24
				invoke hash_raw
				if rv0 == 0 then
					rv0 = 0
				else
					// Prefix "$2b$CC$"
					t0 = 0x24
					mem8[out_p + 0] = t0
					t0 = 0x32
					mem8[out_p + 1] = t0
					t0 = 0x62
					mem8[out_p + 2] = t0
					t0 = 0x24
					mem8[out_p + 3] = t0

					cost_v = mem32[p_reg + BcryptParams.cost]
					t0 = 0
					while cost_v >=u 10 do
						t0 += 1
						cost_v -= 10
					end
					t0 += 0x30
					mem8[out_p + 4] = t0
					t1 = cost_v
					t1 += 0x30
					mem8[out_p + 5] = t1
					t0 = 0x24
					mem8[out_p + 6] = t0

					// 22-char base64 salt at out60 + 7
					a0 = mem64[p_reg + BcryptParams.salt16]
					a1 = SALT_SIZE
					a2 = out_p
					a2 += 7
					a3 = 22
					invoke b64_encode

					// 31-char base64 hash (first 23 bytes of raw24) at out60 + 29
					addr_stack @a0, frame.raw24
					a1 = MCF_HASH_BYTES
					a2 = out_p
					a2 += 29
					a3 = 31
					invoke b64_encode

					// Wipe raw24
					addr_stack @a0, frame.raw24
					a1 = RAW_HASH_SIZE
					invoke ct.memzero

					rv0 = 1
				end
			end
		end
		ret
	end

// verify_mcf(password: *const u8, password_len: usize, mcf60: *const u8, mcf_len: usize): bool
align 16
verify_mcf:
	do
		let in_pw @ abi.arg0, in_pwlen @ abi.arg1, in_mcf @ abi.arg2, in_mcflen @ abi.arg3
		let pw_p @ abi.s0, pw_len @ abi.s1, mcf_p @ abi.s2, cost_v @ abi.s3, ok_v @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		if in_mcf == 0 then
			rv0 = 0
			ret
		end
		if in_mcflen ~= MCF_SIZE then
			rv0 = 0
			ret
		end
		if in_pwlen ~= 0 then
			if in_pw == 0 then
				rv0 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(salt16: u8[16], raw24: u8[24], hash31: u8[32], params: BcryptParams), align 16
			pw_p = in_pw
			pw_len = in_pwlen
			mcf_p = in_mcf
			ok_v = 0

			// Parse "$2[b|a|y]$CC$"
			t0 = mem8[mcf_p + 0]
			if t0 == 0x24 then
				t0 = mem8[mcf_p + 1]
				if t0 == 0x32 then
					t0 = mem8[mcf_p + 2]
					t1 = 0
					if t0 == 0x62 then
						t1 = 1
					end
					if t0 == 0x61 then
						t1 = 1
					end
					if t0 == 0x79 then
						t1 = 1
					end
					if t1 == 1 then
						t0 = mem8[mcf_p + 3]
						if t0 == 0x24 then
							t0 = mem8[mcf_p + 6]
							if t0 == 0x24 then
								// Parse two decimal digits for cost
								t0 = mem8[mcf_p + 4]
								t1 = mem8[mcf_p + 5]
								if t0 >=u 0x30 then
									if t0 <=u 0x39 then
										if t1 >=u 0x30 then
											if t1 <=u 0x39 then
												t0 -= 0x30
												t1 -= 0x30
												// cost = t0 * 10 + t1
												cost_v = t0
												cost_v <<= 3
												t0 <<= 1
												cost_v += t0
												cost_v += t1

												if cost_v >=u MIN_COST then
													if cost_v <=u MAX_COST then
														// Decode 22-char salt into salt16
														a0 = mcf_p
														a0 += 7
														a1 = 22
														addr_stack @a2, frame.salt16
														a3 = SALT_SIZE
														invoke b64_decode
														if rv1 == 1 then
															if rv0 == SALT_SIZE then
																// Build BcryptParams on stack
																addr_stack @t0, frame.params
																mem64[t0 + BcryptParams.password] = pw_p
																mem64[t0 + BcryptParams.password_len] = pw_len
																addr_stack @t1, frame.salt16
																mem64[t0 + BcryptParams.salt16] = t1
																mem32[t0 + BcryptParams.cost] = cost_v:32
																t1 = 0
																mem32[t0 + BcryptParams._pad] = t1:32
																mem64[t0 + BcryptParams.out60] = t1

																a0 = t0
																addr_stack @a1, frame.raw24
																invoke hash_raw
																if rv0 == 1 then
																	addr_stack @a0, frame.raw24
																	a1 = MCF_HASH_BYTES
																	addr_stack @a2, frame.hash31
																	a3 = 31
																	invoke b64_encode
																	if rv1 == 1 then
																		if rv0 == 31 then
																			addr_stack @a0, frame.hash31
																			a1 = mcf_p
																			a1 += 29
																			a2 = 31
																			invoke ct.eq
																			ok_v = rv0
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
					end
				end
			end

			// Wipe stack state unconditionally
			addr_stack @a0, frame.salt16
			a1 = SALT_SIZE
			invoke ct.memzero

			addr_stack @a0, frame.raw24
			a1 = RAW_HASH_SIZE
			invoke ct.memzero

			addr_stack @a0, frame.hash31
			a1 = 32
			invoke ct.memzero

			addr_stack @a0, frame.params
			a1 = BcryptParams.SIZE
			invoke ct.memzero

			rv0 = ok_v
		end
		ret
	end

end
