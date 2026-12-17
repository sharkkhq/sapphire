// WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY
// std/crypto/classical/polyalphabetic.asm — Layer 1: Classical Polyalphabetic Ciphers
// Provides Vigenere, Beaufort (reciprocal), Autokey, and Vernam one-time pad XOR.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero global mutable state).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Parameter Structs (C layout)
// ============================================================================

struct PolyParams, layout=c
	src:     u64	// +0   *const u8
	len:     u64	// +8   usize
	dst:     u64	// +16  *u8
	key:     u64	// +24  *const u8
	key_len: u64	// +32  usize
end
assert PolyParams.SIZE == 40
assert PolyParams.src == 0
assert PolyParams.len == 8
assert PolyParams.dst == 16
assert PolyParams.key == 24
assert PolyParams.key_len == 32

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function vigenere_encrypt(p: *const PolyParams): bool
contract vigenere_encrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function vigenere_decrypt(p: *const PolyParams): bool
contract vigenere_decrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function beaufort(p: *const PolyParams): bool
contract beaufort
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function autokey_encrypt(p: *const PolyParams): bool
contract autokey_encrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function autokey_decrypt(p: *const PolyParams): bool
contract autokey_decrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function vernam_xor(src: *const u8, len: usize, key: *const u8, dst: *u8)
contract vernam_xor
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _validate_alpha_key
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _validate_alpha_key(key: *const u8, key_len: usize) -> bool (1 if key_len > 0 and all ASCII alpha)
align 16
_validate_alpha_key:
	do
		let key @ abi.arg0, klen @ abi.arg1, rv @ abi.ret0
		let c @ abi.t0, ok @ abi.t1

		if key == 0 then
			rv = 0
			ret
		end
		if klen == 0 then
			rv = 0
			ret
		end
		ok = 1
		while klen ~= 0 do
			c = mem8[key]
			if c >=u 65 then
				if c <=u 90 then
					// valid uppercase
				else
					if c >=u 97 then
						if c <=u 122 then
							// valid lowercase
						else
							ok = 0
							break
						end
					else
						ok = 0
						break
					end
				end
			else
				ok = 0
				break
			end
			key += 1
			klen -= 1
		end
		rv = ok
		ret
	end

align 16
vigenere_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, key @ abi.s3, klen @ abi.s4
		let c @ abi.t0, k @ abi.t1, kidx @ abi.arg2, base @ abi.arg3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + PolyParams.src]
				len = mem64[a0 + PolyParams.len]
				dst = mem64[a0 + PolyParams.dst]
				key = mem64[a0 + PolyParams.key]
				klen = mem64[a0 + PolyParams.key_len]

				a0 = key
				a1 = klen
				invoke _validate_alpha_key
				if rv == 0 then
					rv = 0
				else
					kidx = 0
					while len ~= 0 do
						c = mem8[src]
						base = 0
						if c >=u 65 then
							if c <=u 90 then
								base = 65
							else
								if c >=u 97 then
									if c <=u 122 then
										base = 97
									end
								end
							end
						end
						if base ~= 0 then
							k = mem8[key + kidx]
							k |= 32
							k -= 97
							c -= base
							c += k
							if c >=u 26 then
								c -= 26
							end
							c += base
							kidx += 1
							if kidx == klen then
								kidx = 0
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
vigenere_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, key @ abi.s3, klen @ abi.s4
		let c @ abi.t0, k @ abi.t1, kidx @ abi.arg2, base @ abi.arg3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + PolyParams.src]
				len = mem64[a0 + PolyParams.len]
				dst = mem64[a0 + PolyParams.dst]
				key = mem64[a0 + PolyParams.key]
				klen = mem64[a0 + PolyParams.key_len]

				a0 = key
				a1 = klen
				invoke _validate_alpha_key
				if rv == 0 then
					rv = 0
				else
					kidx = 0
					while len ~= 0 do
						c = mem8[src]
						base = 0
						if c >=u 65 then
							if c <=u 90 then
								base = 65
							else
								if c >=u 97 then
									if c <=u 122 then
										base = 97
									end
								end
							end
						end
						if base ~= 0 then
							k = mem8[key + kidx]
							k |= 32
							k -= 97
							c -= base
							c += 26
							c -= k
							if c >=u 26 then
								c -= 26
							end
							c += base
							kidx += 1
							if kidx == klen then
								kidx = 0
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
beaufort:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, key @ abi.s3, klen @ abi.s4
		let c @ abi.t0, k @ abi.t1, kidx @ abi.arg2, base @ abi.arg3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + PolyParams.src]
				len = mem64[a0 + PolyParams.len]
				dst = mem64[a0 + PolyParams.dst]
				key = mem64[a0 + PolyParams.key]
				klen = mem64[a0 + PolyParams.key_len]

				a0 = key
				a1 = klen
				invoke _validate_alpha_key
				if rv == 0 then
					rv = 0
				else
					kidx = 0
					while len ~= 0 do
						c = mem8[src]
						base = 0
						if c >=u 65 then
							if c <=u 90 then
								base = 65
							else
								if c >=u 97 then
									if c <=u 122 then
										base = 97
									end
								end
							end
						end
						if base ~= 0 then
							k = mem8[key + kidx]
							k |= 32
							k -= 97
							c -= base
							k += 26
							k -= c
							if k >=u 26 then
								k -= 26
							end
							c = k
							c += base
							kidx += 1
							if kidx == klen then
								kidx = 0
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
autokey_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, key @ abi.s3, klen @ abi.s4
		let c @ abi.t0, k @ abi.t1, pt_ptr @ abi.arg2, base @ abi.arg3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + PolyParams.src]
				len = mem64[a0 + PolyParams.len]
				dst = mem64[a0 + PolyParams.dst]
				key = mem64[a0 + PolyParams.key]
				klen = mem64[a0 + PolyParams.key_len]

				a0 = key
				a1 = klen
				invoke _validate_alpha_key
				if rv == 0 then
					rv = 0
				else
					pt_ptr = src
					while len ~= 0 do
						c = mem8[src]
						base = 0
						if c >=u 65 then
							if c <=u 90 then
								base = 65
							else
								if c >=u 97 then
									if c <=u 122 then
										base = 97
									end
								end
							end
						end
						if base ~= 0 then
							if klen ~= 0 then
								k = mem8[key]
								key += 1
								klen -= 1
							else
								// Advance pt_ptr to next alpha byte in plaintext
								repeat
									k = mem8[pt_ptr]
									pt_ptr += 1
									if k >=u 65 then
										if k <=u 90 then
											break
										end
									end
									if k >=u 97 then
										if k <=u 122 then
											break
										end
									end
								until k == 0
							end
							k |= 32
							k -= 97
							c -= base
							c += k
							if c >=u 26 then
								c -= 26
							end
							c += base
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
autokey_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, key @ abi.s3, klen @ abi.s4
		let c @ abi.t0, k @ abi.t1, pt_ptr @ abi.arg2, base @ abi.arg3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + PolyParams.src]
				len = mem64[a0 + PolyParams.len]
				dst = mem64[a0 + PolyParams.dst]
				key = mem64[a0 + PolyParams.key]
				klen = mem64[a0 + PolyParams.key_len]

				a0 = key
				a1 = klen
				invoke _validate_alpha_key
				if rv == 0 then
					rv = 0
				else
					pt_ptr = dst
					while len ~= 0 do
						c = mem8[src]
						base = 0
						if c >=u 65 then
							if c <=u 90 then
								base = 65
							else
								if c >=u 97 then
									if c <=u 122 then
										base = 97
									end
								end
							end
						end
						if base ~= 0 then
							if klen ~= 0 then
								k = mem8[key]
								key += 1
								klen -= 1
							else
								// Advance pt_ptr to next alpha byte already decrypted in dst
								repeat
									k = mem8[pt_ptr]
									pt_ptr += 1
									if k >=u 65 then
										if k <=u 90 then
											break
										end
									end
									if k >=u 97 then
										if k <=u 122 then
											break
										end
									end
								until k == 0
							end
							k |= 32
							k -= 97
							c -= base
							c += 26
							c -= k
							if c >=u 26 then
								c -= 26
							end
							c += base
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
vernam_xor:
	do
		let src @ abi.arg0, len @ abi.arg1, key @ abi.arg2, dst @ abi.arg3
		let sb @ abi.t0, kb @ abi.t1

		while len ~= 0 do
			sb = mem8[src]
			kb = mem8[key]
			sb ~= kb
			mem8[dst] = sb
			src += 1
			key += 1
			dst += 1
			len -= 1
		end
		ret
	end
end
