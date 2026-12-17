// WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY
// std/crypto/classical/chaocipher.asm — Layer 1: John F. Byrne's 1918 Chaocipher
// Exact Exhibit 1 left/right 26-character dynamic alphabet cipher with zenith/nadir permutation.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero global mutable state).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Structs (C layout)
// ============================================================================

struct ChaoState, layout=c
	left:  u8[26]	// +0   26-char ciphertext alphabet ('A'..'Z')
	right: u8[26]	// +26  26-char plaintext alphabet ('A'..'Z')
	_pad:  u8[4]	// +52  alignment padding
end
assert ChaoState.SIZE == 56
assert ChaoState.left == 0
assert ChaoState.right == 26

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *ChaoState, left26: *const u8, right26: *const u8): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 176
	stack_net 0
end

// hydro: function encrypt(st: *ChaoState, src: *const u8, len: usize, dst: *u8)
contract encrypt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function decrypt(st: *ChaoState, src: *const u8, len: usize, dst: *u8)
contract decrypt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _validate_and_copy26
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _permute
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _validate_and_copy26(src26: *const u8, dst26: *u8) -> bool
// Validates that src26 is a permutation of A..Z (case-insensitive) and copies uppercase to dst26.
align 16
_validate_and_copy26:
	do
		let src @ abi.arg0, dst @ abi.arg1, rv @ abi.ret0
		let seen_p @ abi.s0, idx @ abi.t0, c @ abi.t1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, locals(seen: u8[32]), align 16
			addr_stack @seen_p, frame.seen
			idx = 0
			c = 0
			while idx <u 26 do
				mem8[seen_p + idx] = c
				idx += 1
			end

			a2 = 1
			idx = 0
			while idx <u 26 do
				c = mem8[src + idx]
				if c >=u 97 then
					if c <=u 122 then
						c -= 32
					end
				end
				if c <u 65 then
					a2 = 0
					break
				end
				if c >u 90 then
					a2 = 0
					break
				end
				mem8[dst + idx] = c
				c -= 65
				a3 = mem8[seen_p + c]
				if a3 ~= 0 then
					a2 = 0
					break
				end
				a3 = 1
				mem8[seen_p + c] = a3
				idx += 1
			end
			rv = a2
		end
		ret
	end

// _permute(st: *ChaoState, idx: usize)
// Exact Chaocipher left & right alphabet permutation after processing letter at `idx`.
align 16
_permute:
	do
		let st_in @ abi.arg0, idx_in @ abi.arg1
		let st @ abi.s0, idx @ abi.s1, tmp_p @ abi.s2
		let i @ abi.t0, j @ abi.t1, c @ abi.arg2, r_p @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, locals(tmp: u8[32]), align 16
			st = st_in
			idx = idx_in
			addr_stack @tmp_p, frame.tmp

			// --- Left alphabet ---
			// 1. Rotate left by idx into tmp[0..25]
			i = 0
			while i <u 26 do
				j = i
				j += idx
				if j >=u 26 then
					j -= 26
				end
				c = mem8[st + j]
				mem8[tmp_p + i] = c
				i += 1
			end
			// 2. Extract tmp[1], shift tmp[2..13] -> tmp[1..12], place extracted at tmp[13]
			c = mem8[tmp_p + 1]
			i = 1
			while i <u 13 do
				j = i
				j += 1
				r_p = mem8[tmp_p + j]
				mem8[tmp_p + i] = r_p
				i += 1
			end
			mem8[tmp_p + 13] = c
			// Copy back to st.left
			i = 0
			while i <u 26 do
				c = mem8[tmp_p + i]
				mem8[st + i] = c
				i += 1
			end

			// --- Right alphabet ---
			// 1. Rotate right by (idx + 1) % 26 into tmp[0..25]
			r_p = st
			r_p += ChaoState.right
			idx += 1
			if idx == 26 then
				idx = 0
			end
			i = 0
			while i <u 26 do
				j = i
				j += idx
				if j >=u 26 then
					j -= 26
				end
				c = mem8[r_p + j]
				mem8[tmp_p + i] = c
				i += 1
			end
			// 2. Extract tmp[2], shift tmp[3..13] -> tmp[2..12], place extracted at tmp[13]
			c = mem8[tmp_p + 2]
			i = 2
			while i <u 13 do
				j = i
				j += 1
				idx = mem8[tmp_p + j]
				mem8[tmp_p + i] = idx
				i += 1
			end
			mem8[tmp_p + 13] = c
			// Copy back to st.right
			i = 0
			while i <u 26 do
				c = mem8[tmp_p + i]
				mem8[r_p + i] = c
				i += 1
			end
		end
		ret
	end

align 16
init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0
		let st @ abi.s0, r_in @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			st = a0
			r_in = a2
			if st == 0 then
				rv = 0
			else
				if a1 == 0 then
					rv = 0
				else
					if r_in == 0 then
						rv = 0
					else
						a0 = a1
						a1 = st
						invoke _validate_and_copy26
						if rv ~= 0 then
							a0 = r_in
							a1 = st
							a1 += ChaoState.right
							invoke _validate_and_copy26
						end
					end
				end
			end
		end
		ret
	end

align 16
encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let st @ abi.s0, src @ abi.s1, len @ abi.s2, dst @ abi.s3, is_lower @ abi.s4
		let c @ abi.t0, idx @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = a0
			src = a1
			len = a2
			dst = a3

			while len ~= 0 do
				c = mem8[src]
				is_lower = 0
				if c >=u 97 then
					if c <=u 122 then
						c -= 32
						is_lower = 1
					end
				end
				if c >=u 65 then
					if c <=u 90 then
						// Find c in st.right
						a2 = st
						a2 += ChaoState.right
						idx = 0
						while idx <u 26 do
							a3 = mem8[a2 + idx]
							if a3 == c then
								break
							end
							idx += 1
						end
						// Output st.left[idx]
						c = mem8[st + idx]
						if is_lower ~= 0 then
							c += 32
						end
						mem8[dst] = c

						a0 = st
						a1 = idx
						invoke _permute
					else
						mem8[dst] = c
					end
				else
					mem8[dst] = c
				end
				src += 1
				dst += 1
				len -= 1
			end
		end
		ret
	end

align 16
decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let st @ abi.s0, src @ abi.s1, len @ abi.s2, dst @ abi.s3, is_lower @ abi.s4
		let c @ abi.t0, idx @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = a0
			src = a1
			len = a2
			dst = a3

			while len ~= 0 do
				c = mem8[src]
				is_lower = 0
				if c >=u 97 then
					if c <=u 122 then
						c -= 32
						is_lower = 1
					end
				end
				if c >=u 65 then
					if c <=u 90 then
						// Find c in st.left
						idx = 0
						while idx <u 26 do
							a3 = mem8[st + idx]
							if a3 == c then
								break
							end
							idx += 1
						end
						// Output st.right[idx]
						a2 = st
						a2 += ChaoState.right
						c = mem8[a2 + idx]
						if is_lower ~= 0 then
							c += 32
						end
						mem8[dst] = c

						a0 = st
						a1 = idx
						invoke _permute
					else
						mem8[dst] = c
					end
				else
					mem8[dst] = c
				end
				src += 1
				dst += 1
				len -= 1
			end
		end
		ret
	end
end
