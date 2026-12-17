// WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY
// std/crypto/classical/substitution.asm — Layer 1: Classical Substitution Ciphers
// Provides Caesar, ROT13, ROT47, Atbash, Affine, Monoalphabetic, and 5x5 Polybius Square.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero global mutable state).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: rodata, text

module_version 1, 0, 0

// ============================================================================
// Parameter Structs (C layout)
// ============================================================================

struct AffineParams, layout=c
	src: u64	// +0   *const u8
	len: u64	// +8   usize
	dst: u64	// +16  *u8
	a:   u32	// +24  multiplier (must satisfy gcd(a, 26) == 1)
	b:   u32	// +28  additive shift
end
assert AffineParams.SIZE == 32
assert AffineParams.src == 0
assert AffineParams.len == 8
assert AffineParams.dst == 16
assert AffineParams.a == 24
assert AffineParams.b == 28

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function caesar_encrypt(src: *const u8, len: usize, dst: *u8, shift: u32)
contract caesar_encrypt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function caesar_decrypt(src: *const u8, len: usize, dst: *u8, shift: u32)
contract caesar_decrypt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 208
	stack_net 0
end

// hydro: function rot13(src: *const u8, len: usize, dst: *u8)
contract rot13
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function rot47(src: *const u8, len: usize, dst: *u8)
contract rot47
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function atbash(src: *const u8, len: usize, dst: *u8)
contract atbash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function affine_encrypt(p: *const AffineParams): bool
contract affine_encrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function affine_decrypt(p: *const AffineParams): bool
contract affine_decrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function mono_substitute(src: *const u8, len: usize, dst: *u8, map26: *const u8)
contract mono_substitute
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function polybius_encode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract polybius_encode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function polybius_decode(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract polybius_decode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _mod26_u32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16

// Multiplicative inverse modulo 26; 0 means gcd(i, 26) != 1.
_inv26:
	byte 0, 1, 0, 9, 0, 21, 0, 15, 0, 3, 0, 19, 0, 0
	byte 0, 7, 0, 23, 0, 11, 0, 5, 0, 17, 0, 25
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _mod26_u32(val: u32) -> u64 (val % 26)
align 16
_mod26_u32:
	do
		let val @ abi.arg0, rem @ abi.t0, count @ abi.t1, bit @ abi.arg1, rv @ abi.ret0
		val:32 = val:32
		rem = 0
		count = 32
		repeat
			rem <<= 1
			bit:32 = val:32
			bit:32 >>= 31
			rem |= bit
			val:32 <<= 1
			if rem >=u 26 then
				rem -= 26
			end
			count -= 1
		until count == 0
		rv = rem
		ret
	end

align 16
caesar_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, shift @ abi.s3
		let c @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			src = a0
			len = a1
			dst = a2
			a0 = a3
			invoke _mod26_u32
			shift = rv
			while len ~= 0 do
				c = mem8[src]
				if c >=u 65 then
					if c <=u 90 then
						tmp = c
						tmp -= 65
						tmp += shift
						if tmp >=u 26 then
							tmp -= 26
						end
						c = tmp
						c += 65
					else
						if c >=u 97 then
							if c <=u 122 then
								tmp = c
								tmp -= 97
								tmp += shift
								if tmp >=u 26 then
									tmp -= 26
								end
								c = tmp
								c += 97
							end
						end
					end
				end
				mem8[dst] = c
				src += 1
				dst += 1
				len -= 1
			end
		end
		ret
	end

align 16
caesar_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, tmp @ abi.t0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, shift @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			src = a0
			len = a1
			dst = a2
			a0 = a3
			invoke _mod26_u32
			shift = rv
			if shift ~= 0 then
				tmp = 26
				tmp -= shift
				shift = tmp
			end
			a0 = src
			a1 = len
			a2 = dst
			a3 = shift
			invoke caesar_encrypt
		end
		ret
	end

align 16
rot13:
	do
		let a3 @ abi.arg3
		a3 = 13
		tail_invoke caesar_encrypt
	end

align 16
rot47:
	do
		let src @ abi.arg0, len @ abi.arg1, dst @ abi.arg2
		let c @ abi.t0, tmp @ abi.t1

		while len ~= 0 do
			c = mem8[src]
			if c >=u 33 then
				if c <=u 126 then
					tmp = c
					tmp -= 33
					tmp += 47
					if tmp >=u 94 then
						tmp -= 94
					end
					c = tmp
					c += 33
				end
			end
			mem8[dst] = c
			src += 1
			dst += 1
			len -= 1
		end
		ret
	end

align 16
atbash:
	do
		let src @ abi.arg0, len @ abi.arg1, dst @ abi.arg2
		let c @ abi.t0, tmp @ abi.t1

		while len ~= 0 do
			c = mem8[src]
			if c >=u 65 then
				if c <=u 90 then
					tmp = 155
					tmp -= c
					c = tmp
				else
					if c >=u 97 then
						if c <=u 122 then
							tmp = 219
							tmp -= c
							c = tmp
						end
					end
				end
			end
			mem8[dst] = c
			src += 1
			dst += 1
			len -= 1
		end
		ret
	end

align 16
affine_encrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, a_val @ abi.s3, b_val @ abi.s4
		let c @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + AffineParams.src]
				len = mem64[a0 + AffineParams.len]
				dst = mem64[a0 + AffineParams.dst]
				a_val = mem32[a0 + AffineParams.a]
				b_val = mem32[a0 + AffineParams.b]

				a0 = a_val
				invoke _mod26_u32
				a_val = rv

				addr.near @tmp, _inv26
				c = mem8[tmp + a_val]
				if c == 0 then
					rv = 0
				else
					a0 = b_val
					invoke _mod26_u32
					b_val = rv

					while len ~= 0 do
						c = mem8[src]
						if c >=u 65 then
							if c <=u 90 then
								tmp = c
								tmp -= 65
								tmp *= a_val
								tmp += b_val
								while tmp >=u 26 do
									tmp -= 26
								end
								c = tmp
								c += 65
							else
								if c >=u 97 then
									if c <=u 122 then
										tmp = c
										tmp -= 97
										tmp *= a_val
										tmp += b_val
										while tmp >=u 26 do
											tmp -= 26
										end
										c = tmp
										c += 97
									end
								end
							end
						end
						mem8[dst] = c
						src += 1
						dst += 1
						len -= 1
					end
					rv = 1
				end
			end
		end
		ret
	end

align 16
affine_decrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, a_inv @ abi.s3, b_val @ abi.s4
		let c @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + AffineParams.src]
				len = mem64[a0 + AffineParams.len]
				dst = mem64[a0 + AffineParams.dst]
				a_inv = mem32[a0 + AffineParams.a]
				b_val = mem32[a0 + AffineParams.b]

				a0 = a_inv
				invoke _mod26_u32
				a_inv = rv

				addr.near @tmp, _inv26
				a_inv = mem8[tmp + a_inv]
				if a_inv == 0 then
					rv = 0
				else
					a0 = b_val
					invoke _mod26_u32
					b_val = rv

					while len ~= 0 do
						c = mem8[src]
						if c >=u 65 then
							if c <=u 90 then
								tmp = c
								tmp -= 65
								tmp += 26
								tmp -= b_val
								if tmp >=u 26 then
									tmp -= 26
								end
								tmp *= a_inv
								while tmp >=u 26 do
									tmp -= 26
								end
								c = tmp
								c += 65
							else
								if c >=u 97 then
									if c <=u 122 then
										tmp = c
										tmp -= 97
										tmp += 26
										tmp -= b_val
										if tmp >=u 26 then
											tmp -= 26
										end
										tmp *= a_inv
										while tmp >=u 26 do
											tmp -= 26
										end
										c = tmp
										c += 97
									end
								end
							end
						end
						mem8[dst] = c
						src += 1
						dst += 1
						len -= 1
					end
					rv = 1
				end
			end
		end
		ret
	end

align 16
mono_substitute:
	do
		let src @ abi.arg0, len @ abi.arg1, dst @ abi.arg2, map26 @ abi.arg3
		let c @ abi.t0, m @ abi.t1

		while len ~= 0 do
			c = mem8[src]
			if c >=u 65 then
				if c <=u 90 then
					c -= 65
					m = mem8[map26 + c]
					if m >=u 97 then
						if m <=u 122 then
							m -= 32
						end
					end
					c = m
				else
					if c >=u 97 then
						if c <=u 122 then
							c -= 97
							m = mem8[map26 + c]
							if m >=u 65 then
								if m <=u 90 then
									m += 32
								end
							end
							c = m
						end
					end
				end
			end
			mem8[dst] = c
			src += 1
			dst += 1
			len -= 1
		end
		ret
	end

align 16
polybius_encode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, dst_cap @ abi.s3, out_len @ abi.s4
		let c @ abi.t0, row @ abi.t1, ok @ abi.arg2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src = a0
			len = a1
			dst = a2
			dst_cap = a3
			out_len = 0
			ok = 1

			while len ~= 0 do
				c = mem8[src]
				if c >=u 97 then
					if c <=u 122 then
						c -= 32
					end
				end
				if c >=u 65 then
					if c <=u 90 then
						c -= 65
						if c >=u 9 then
							c -= 1
						end
						row = out_len
						row += 2
						if row >u dst_cap then
							ok = 0
							break
						end
						row = 0
						while c >=u 5 do
							c -= 5
							row += 1
						end
						row += 49
						c += 49
						mem8[dst + out_len] = row
						out_len += 1
						mem8[dst + out_len] = c
						out_len += 1
					end
				end
				src += 1
				len -= 1
			end

			if ok == 0 then
				rv0 = 0
				rv1 = 0
			else
				rv0 = out_len
				rv1 = 1
			end
		end
		ret
	end

align 16
polybius_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, dst_cap @ abi.s3, out_len @ abi.s4
		let r_ch @ abi.t0, c_ch @ abi.t1, ok @ abi.arg2, tmp @ abi.arg3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src = a0
			len = a1
			dst = a2
			dst_cap = a3
			out_len = 0
			ok = 1

			r_ch = len
			r_ch &= 1
			if r_ch ~= 0 then
				ok = 0
			else
				while len ~= 0 do
					r_ch = mem8[src]
					c_ch = mem8[src + 1]
					if r_ch <u 49 then
						ok = 0
						break
					end
					if r_ch >u 53 then
						ok = 0
						break
					end
					if c_ch <u 49 then
						ok = 0
						break
					end
					if c_ch >u 53 then
						ok = 0
						break
					end
					if out_len >=u dst_cap then
						ok = 0
						break
					end
					r_ch -= 49
					c_ch -= 49
					tmp = r_ch
					tmp <<= 2
					r_ch += tmp
					r_ch += c_ch
					if r_ch >=u 9 then
						r_ch += 1
					end
					r_ch += 65
					mem8[dst + out_len] = r_ch
					out_len += 1
					src += 2
					len -= 2
				end
			end

			if ok == 0 then
				rv0 = 0
				rv1 = 0
			else
				rv0 = out_len
				rv1 = 1
			end
		end
		ret
	end
end
