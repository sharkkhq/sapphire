// WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY
// std/crypto/classical/digraph.asm — Layer 1: Classical Digraph & Matrix Ciphers
// Provides Playfair, Four-Square, and Hill 2x2 / 3x3 (modulo 26) ciphers.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero global mutable state).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: rodata, text

module_version 1, 0, 0

// ============================================================================
// Parameter Structs (C layout)
// ============================================================================

struct PlayfairParams, layout=c
	src:     u64	// +0   *const u8
	len:     u64	// +8   usize
	dst:     u64	// +16  *u8
	dst_cap: u64	// +24  usize
	table25: u64	// +32  *const u8 (25-byte 5x5 Playfair table, J merged with I)
end
assert PlayfairParams.SIZE == 40
assert PlayfairParams.src == 0
assert PlayfairParams.len == 8
assert PlayfairParams.dst == 16
assert PlayfairParams.dst_cap == 24
assert PlayfairParams.table25 == 32

struct FourSquareParams, layout=c
	src:         u64	// +0   *const u8
	len:         u64	// +8   usize
	dst:         u64	// +16  *u8
	dst_cap:     u64	// +24  usize
	top_right25: u64	// +32  *const u8 (25-byte 5x5 key 1 table)
	bot_left25:  u64	// +40  *const u8 (25-byte 5x5 key 2 table)
end
assert FourSquareParams.SIZE == 48
assert FourSquareParams.src == 0
assert FourSquareParams.len == 8
assert FourSquareParams.dst == 16
assert FourSquareParams.dst_cap == 24
assert FourSquareParams.top_right25 == 32
assert FourSquareParams.bot_left25 == 40

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function playfair_build_key(key: *const u8, key_len: usize, table25: *u8)
contract playfair_build_key
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function playfair_encrypt(p: *const PlayfairParams): (usize, bool)
contract playfair_encrypt
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function playfair_decrypt(p: *const PlayfairParams): (usize, bool)
contract playfair_decrypt
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function four_square_encrypt(p: *const FourSquareParams): (usize, bool)
contract four_square_encrypt
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function four_square_decrypt(p: *const FourSquareParams): (usize, bool)
contract four_square_decrypt
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function hill_encrypt_2x2(src: *const u8, len: usize, dst: *u8, mat4: *const u8): bool
contract hill_encrypt_2x2
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function hill_decrypt_2x2(src: *const u8, len: usize, dst: *u8, mat4: *const u8): bool
contract hill_decrypt_2x2
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

// hydro: function hill_encrypt_3x3(src: *const u8, len: usize, dst: *u8, mat9: *const u8): bool
contract hill_encrypt_3x3
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function hill_decrypt_3x3(src: *const u8, len: usize, dst: *u8, mat9: *const u8): bool
contract hill_decrypt_3x3
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

contract _find25
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _mod26_small
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _hill_2x2_apply
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _hill_3x3_inv
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _hill_3x3_apply
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16

_plain25:
	byte 65, 66, 67, 68, 69	// ABCDE
	byte 70, 71, 72, 73, 75	// FGHIK
	byte 76, 77, 78, 79, 80	// LMNOP
	byte 81, 82, 83, 84, 85	// QRSTU
	byte 86, 87, 88, 89, 90	// VWXYZ

_inv26:
	byte 0, 1, 0, 9, 0, 21, 0, 15, 0, 3, 0, 19, 0, 0
	byte 0, 7, 0, 23, 0, 11, 0, 5, 0, 17, 0, 25
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _find25(table25: *const u8, ch: u8) -> (ret0=row, ret1=col) or (255, 255) if not found
align 16
_find25:
	do
		let tbl @ abi.arg0, chr @ abi.arg1
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let idx @ abi.t0, cur @ abi.t1

		idx = 0
		while idx <u 25 do
			cur = mem8[tbl + idx]
			if cur == chr then
				cur = 0
				while idx >=u 5 do
					idx -= 5
					cur += 1
				end
				rv0 = cur
				rv1 = idx
				ret
			end
			idx += 1
		end
		rv0 = 255
		rv1 = 255
		ret
	end

// _mod26_small(val: u64) -> u64 (val % 26, suitable for val < 65536)
align 16
_mod26_small:
	do
		let val @ abi.arg0, rv @ abi.ret0, tmp @ abi.t0
		tmp = val
		while tmp >=u 2600 do
			tmp -= 2600
		end
		while tmp >=u 260 do
			tmp -= 260
		end
		while tmp >=u 26 do
			tmp -= 26
		end
		rv = tmp
		ret
	end

align 16
playfair_build_key:
	do
		let key_in @ abi.arg0, klen_in @ abi.arg1, tbl_in @ abi.arg2
		let key @ abi.s0, klen @ abi.s1, tbl @ abi.s2, out_idx @ abi.s3, seen_p @ abi.s4
		let c @ abi.t0, idx @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seen: u8[32]), align 16
			key = key_in
			klen = klen_in
			tbl = tbl_in
			out_idx = 0
			addr_stack @seen_p, frame.seen

			// Zero seen[0..25]
			idx = 0
			c = 0
			while idx <u 26 do
				mem8[seen_p + idx] = c
				idx += 1
			end

			// Process key bytes
			while klen ~= 0 do
				c = mem8[key]
				if c >=u 97 then
					if c <=u 122 then
						c -= 32
					end
				end
				if c >=u 65 then
					if c <=u 90 then
						if c == 74 then
							c = 73	// J -> I
						end
						idx = c
						idx -= 65
						key_in = mem8[seen_p + idx]
						if key_in == 0 then
							key_in = 1
							mem8[seen_p + idx] = key_in
							mem8[tbl + out_idx] = c
							out_idx += 1
						end
					end
				end
				key += 1
				klen -= 1
			end

			// Fill remaining alphabet A..Z excluding J
			idx = 0
			while idx <u 26 do
				if idx ~= 9 then
					key_in = mem8[seen_p + idx]
					if key_in == 0 then
						c = idx
						c += 65
						mem8[tbl + out_idx] = c
						out_idx += 1
					end
				end
				idx += 1
			end
		end
		ret
	end

align 16
playfair_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let p @ abi.s0, pos @ abi.s1, len @ abi.s2, out_len @ abi.s3, tbl @ abi.s4
		let c1 @ abi.t0, c2 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r1: u64, col1: u64, r2: u64, col2: u64, ch1: u64, ch2: u64, ok: u64), align 16
			p = a0
			out_len = 0
			c1 = 0
			mem64[stack + frame.ok] = c1

			if p ~= 0 then
				tbl = mem64[p + PlayfairParams.table25]
				if tbl ~= 0 then
					c1 = 1
					mem64[stack + frame.ok] = c1
					pos = 0
					len = mem64[p + PlayfairParams.len]

					while pos <u len do
						// Find first alpha letter
						a0 = mem64[p + PlayfairParams.src]
						c1 = 0
						while pos <u len do
							c2 = mem8[a0 + pos]
							pos += 1
							if c2 >=u 97 then
								if c2 <=u 122 then
									c2 -= 32
								end
							end
							if c2 >=u 65 then
								if c2 <=u 90 then
									if c2 == 74 then
										c2 = 73
									end
									c1 = c2
									break
								end
							end
						end
						if c1 == 0 then
							break
						end
						mem64[stack + frame.ch1] = c1

						// Peek next alpha letter
						c2 = 0
						a1 = pos
						while a1 <u len do
							c1 = mem8[a0 + a1]
							if c1 >=u 97 then
								if c1 <=u 122 then
									c1 -= 32
								end
							end
							if c1 >=u 65 then
								if c1 <=u 90 then
									if c1 == 74 then
										c1 = 73
									end
									c2 = c1
									break
								end
							end
							a1 += 1
						end

						c1 = mem64[stack + frame.ch1]
						if c2 == 0 then
							// Trailing single letter: pad with X (or Q if ch1 == X)
							if c1 == 88 then
								c2 = 81
							else
								c2 = 88
							end
						else
							if c2 == c1 then
								// Repeated pair: insert X (or Q if X) and do not consume second char
								if c1 == 88 then
									c2 = 81
								else
									c2 = 88
								end
							else
								// Consume second char
								pos = a1
								pos += 1
							end
						end
						mem64[stack + frame.ch2] = c2

						// Capacity check
						c1 = out_len
						c1 += 2
						c2 = mem64[p + PlayfairParams.dst_cap]
						if c1 >u c2 then
							c1 = 0
							mem64[stack + frame.ok] = c1
							break
						end

						a0 = tbl
						a1 = mem64[stack + frame.ch1]
						invoke _find25
						if rv0 == 255 then
							c1 = 0
							mem64[stack + frame.ok] = c1
							break
						end
						mem64[stack + frame.r1] = rv0
						mem64[stack + frame.col1] = rv1

						a0 = tbl
						a1 = mem64[stack + frame.ch2]
						invoke _find25
						if rv0 == 255 then
							c1 = 0
							mem64[stack + frame.ok] = c1
							break
						end
						mem64[stack + frame.r2] = rv0
						mem64[stack + frame.col2] = rv1

						c1 = mem64[stack + frame.r1]
						c2 = mem64[stack + frame.r2]
						if c1 == c2 then
							// Same row: shift right
							c1 = mem64[stack + frame.col1]
							c1 += 1
							if c1 == 5 then
								c1 = 0
							end
							mem64[stack + frame.col1] = c1

							c2 = mem64[stack + frame.col2]
							c2 += 1
							if c2 == 5 then
								c2 = 0
							end
							mem64[stack + frame.col2] = c2
						else
							c1 = mem64[stack + frame.col1]
							c2 = mem64[stack + frame.col2]
							if c1 == c2 then
								// Same col: shift down
								c1 = mem64[stack + frame.r1]
								c1 += 1
								if c1 == 5 then
									c1 = 0
								end
								mem64[stack + frame.r1] = c1

								c2 = mem64[stack + frame.r2]
								c2 += 1
								if c2 == 5 then
									c2 = 0
								end
								mem64[stack + frame.r2] = c2
							else
								// Rectangle: swap columns
								mem64[stack + frame.col1] = c2
								mem64[stack + frame.col2] = c1
							end
						end

						// Emit table25[r1*5 + col1] and table25[r2*5 + col2]
						a0 = mem64[p + PlayfairParams.dst]
						c1 = mem64[stack + frame.r1]
						c2 = c1
						c2 <<= 2
						c1 += c2
						c2 = mem64[stack + frame.col1]
						c1 += c2
						c1 = mem8[tbl + c1]
						mem8[a0 + out_len] = c1
						out_len += 1

						c1 = mem64[stack + frame.r2]
						c2 = c1
						c2 <<= 2
						c1 += c2
						c2 = mem64[stack + frame.col2]
						c1 += c2
						c1 = mem8[tbl + c1]
						mem8[a0 + out_len] = c1
						out_len += 1
					end
				end
			end

			c1 = mem64[stack + frame.ok]
			if c1 == 0 then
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
playfair_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let p @ abi.s0, pos @ abi.s1, len @ abi.s2, out_len @ abi.s3, tbl @ abi.s4
		let c1 @ abi.t0, c2 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r1: u64, col1: u64, r2: u64, col2: u64, ch1: u64, ch2: u64, ok: u64), align 16
			p = a0
			out_len = 0
			c1 = 0
			mem64[stack + frame.ok] = c1

			if p ~= 0 then
				tbl = mem64[p + PlayfairParams.table25]
				if tbl ~= 0 then
					c1 = 1
					mem64[stack + frame.ok] = c1
					pos = 0
					len = mem64[p + PlayfairParams.len]

					while pos <u len do
						a0 = mem64[p + PlayfairParams.src]
						c1 = 0
						while pos <u len do
							c2 = mem8[a0 + pos]
							pos += 1
							if c2 >=u 97 then
								if c2 <=u 122 then
									c2 -= 32
								end
							end
							if c2 >=u 65 then
								if c2 <=u 90 then
									if c2 == 74 then
										c2 = 73
									end
									c1 = c2
									break
								end
							end
						end
						if c1 == 0 then
							break
						end
						mem64[stack + frame.ch1] = c1

						c2 = 0
						while pos <u len do
							c1 = mem8[a0 + pos]
							pos += 1
							if c1 >=u 97 then
								if c1 <=u 122 then
									c1 -= 32
								end
							end
							if c1 >=u 65 then
								if c1 <=u 90 then
									if c1 == 74 then
										c1 = 73
									end
									c2 = c1
									break
								end
							end
						end
						if c2 == 0 then
							// Odd number of ciphertext letters -> invalid
							c1 = 0
							mem64[stack + frame.ok] = c1
							break
						end
						mem64[stack + frame.ch2] = c2

						c1 = out_len
						c1 += 2
						c2 = mem64[p + PlayfairParams.dst_cap]
						if c1 >u c2 then
							c1 = 0
							mem64[stack + frame.ok] = c1
							break
						end

						a0 = tbl
						a1 = mem64[stack + frame.ch1]
						invoke _find25
						if rv0 == 255 then
							c1 = 0
							mem64[stack + frame.ok] = c1
							break
						end
						mem64[stack + frame.r1] = rv0
						mem64[stack + frame.col1] = rv1

						a0 = tbl
						a1 = mem64[stack + frame.ch2]
						invoke _find25
						if rv0 == 255 then
							c1 = 0
							mem64[stack + frame.ok] = c1
							break
						end
						mem64[stack + frame.r2] = rv0
						mem64[stack + frame.col2] = rv1

						c1 = mem64[stack + frame.r1]
						c2 = mem64[stack + frame.r2]
						if c1 == c2 then
							// Same row: shift left
							c1 = mem64[stack + frame.col1]
							if c1 == 0 then
								c1 = 4
							else
								c1 -= 1
							end
							mem64[stack + frame.col1] = c1

							c2 = mem64[stack + frame.col2]
							if c2 == 0 then
								c2 = 4
							else
								c2 -= 1
							end
							mem64[stack + frame.col2] = c2
						else
							c1 = mem64[stack + frame.col1]
							c2 = mem64[stack + frame.col2]
							if c1 == c2 then
								// Same col: shift up
								c1 = mem64[stack + frame.r1]
								if c1 == 0 then
									c1 = 4
								else
									c1 -= 1
								end
								mem64[stack + frame.r1] = c1

								c2 = mem64[stack + frame.r2]
								if c2 == 0 then
									c2 = 4
								else
									c2 -= 1
								end
								mem64[stack + frame.r2] = c2
							else
								// Rectangle: swap columns
								mem64[stack + frame.col1] = c2
								mem64[stack + frame.col2] = c1
							end
						end

						a0 = mem64[p + PlayfairParams.dst]
						c1 = mem64[stack + frame.r1]
						c2 = c1
						c2 <<= 2
						c1 += c2
						c2 = mem64[stack + frame.col1]
						c1 += c2
						c1 = mem8[tbl + c1]
						mem8[a0 + out_len] = c1
						out_len += 1

						c1 = mem64[stack + frame.r2]
						c2 = c1
						c2 <<= 2
						c1 += c2
						c2 = mem64[stack + frame.col2]
						c1 += c2
						c1 = mem8[tbl + c1]
						mem8[a0 + out_len] = c1
						out_len += 1
					end
				end
			end

			c1 = mem64[stack + frame.ok]
			if c1 == 0 then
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
four_square_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let p @ abi.s0, pos @ abi.s1, len @ abi.s2, out_len @ abi.s3, plain @ abi.s4
		let c1 @ abi.t0, c2 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r1: u64, col1: u64, r2: u64, col2: u64, ch1: u64, ch2: u64, ok: u64), align 16
			p = a0
			out_len = 0
			c1 = 0
			mem64[stack + frame.ok] = c1

			if p ~= 0 then
				c1 = mem64[p + FourSquareParams.top_right25]
				c2 = mem64[p + FourSquareParams.bot_left25]
				if c1 ~= 0 then
					if c2 ~= 0 then
						c1 = 1
						mem64[stack + frame.ok] = c1
						addr.near @plain, _plain25
						pos = 0
						len = mem64[p + FourSquareParams.len]

						while pos <u len do
							a0 = mem64[p + FourSquareParams.src]
							c1 = 0
							while pos <u len do
								c2 = mem8[a0 + pos]
								pos += 1
								if c2 >=u 97 then
									if c2 <=u 122 then
										c2 -= 32
									end
								end
								if c2 >=u 65 then
									if c2 <=u 90 then
										if c2 == 74 then
											c2 = 73
										end
										c1 = c2
										break
									end
								end
							end
							if c1 == 0 then
								break
							end
							mem64[stack + frame.ch1] = c1

							c2 = 0
							while pos <u len do
								c1 = mem8[a0 + pos]
								pos += 1
								if c1 >=u 97 then
									if c1 <=u 122 then
										c1 -= 32
									end
								end
								if c1 >=u 65 then
									if c1 <=u 90 then
										if c1 == 74 then
											c1 = 73
										end
										c2 = c1
										break
									end
								end
							end
							if c2 == 0 then
								c2 = 88	// Pad odd trailing char with X
							end
							mem64[stack + frame.ch2] = c2

							c1 = out_len
							c1 += 2
							c2 = mem64[p + FourSquareParams.dst_cap]
							if c1 >u c2 then
								c1 = 0
								mem64[stack + frame.ok] = c1
								break
							end

							a0 = plain
							a1 = mem64[stack + frame.ch1]
							invoke _find25
							mem64[stack + frame.r1] = rv0
							mem64[stack + frame.col1] = rv1

							a0 = plain
							a1 = mem64[stack + frame.ch2]
							invoke _find25
							mem64[stack + frame.r2] = rv0
							mem64[stack + frame.col2] = rv1

							// Emit top_right25[r1*5 + col2] and bot_left25[r2*5 + col1]
							a0 = mem64[p + FourSquareParams.dst]
							a1 = mem64[p + FourSquareParams.top_right25]
							c1 = mem64[stack + frame.r1]
							c2 = c1
							c2 <<= 2
							c1 += c2
							c2 = mem64[stack + frame.col2]
							c1 += c2
							c1 = mem8[a1 + c1]
							mem8[a0 + out_len] = c1
							out_len += 1

							a1 = mem64[p + FourSquareParams.bot_left25]
							c1 = mem64[stack + frame.r2]
							c2 = c1
							c2 <<= 2
							c1 += c2
							c2 = mem64[stack + frame.col1]
							c1 += c2
							c1 = mem8[a1 + c1]
							mem8[a0 + out_len] = c1
							out_len += 1
						end
					end
				end
			end

			c1 = mem64[stack + frame.ok]
			if c1 == 0 then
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
four_square_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let p @ abi.s0, pos @ abi.s1, len @ abi.s2, out_len @ abi.s3, plain @ abi.s4
		let c1 @ abi.t0, c2 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r1: u64, col2: u64, r2: u64, col1: u64, ch1: u64, ch2: u64, ok: u64), align 16
			p = a0
			out_len = 0
			c1 = 0
			mem64[stack + frame.ok] = c1

			if p ~= 0 then
				c1 = mem64[p + FourSquareParams.top_right25]
				c2 = mem64[p + FourSquareParams.bot_left25]
				if c1 ~= 0 then
					if c2 ~= 0 then
						c1 = 1
						mem64[stack + frame.ok] = c1
						addr.near @plain, _plain25
						pos = 0
						len = mem64[p + FourSquareParams.len]

						while pos <u len do
							a0 = mem64[p + FourSquareParams.src]
							c1 = 0
							while pos <u len do
								c2 = mem8[a0 + pos]
								pos += 1
								if c2 >=u 97 then
									if c2 <=u 122 then
										c2 -= 32
									end
								end
								if c2 >=u 65 then
									if c2 <=u 90 then
										if c2 == 74 then
											c2 = 73
										end
										c1 = c2
										break
									end
								end
							end
							if c1 == 0 then
								break
							end
							mem64[stack + frame.ch1] = c1

							c2 = 0
							while pos <u len do
								c1 = mem8[a0 + pos]
								pos += 1
								if c1 >=u 97 then
									if c1 <=u 122 then
										c1 -= 32
									end
								end
								if c1 >=u 65 then
									if c1 <=u 90 then
										if c1 == 74 then
											c1 = 73
										end
										c2 = c1
										break
									end
								end
							end
							if c2 == 0 then
								c1 = 0
								mem64[stack + frame.ok] = c1
								break
							end
							mem64[stack + frame.ch2] = c2

							c1 = out_len
							c1 += 2
							c2 = mem64[p + FourSquareParams.dst_cap]
							if c1 >u c2 then
								c1 = 0
								mem64[stack + frame.ok] = c1
								break
							end

							a0 = mem64[p + FourSquareParams.top_right25]
							a1 = mem64[stack + frame.ch1]
							invoke _find25
							if rv0 == 255 then
								c1 = 0
								mem64[stack + frame.ok] = c1
								break
							end
							mem64[stack + frame.r1] = rv0
							mem64[stack + frame.col2] = rv1

							a0 = mem64[p + FourSquareParams.bot_left25]
							a1 = mem64[stack + frame.ch2]
							invoke _find25
							if rv0 == 255 then
								c1 = 0
								mem64[stack + frame.ok] = c1
								break
							end
							mem64[stack + frame.r2] = rv0
							mem64[stack + frame.col1] = rv1

							// Emit plain[r1*5 + col1] and plain[r2*5 + col2]
							a0 = mem64[p + FourSquareParams.dst]
							c1 = mem64[stack + frame.r1]
							c2 = c1
							c2 <<= 2
							c1 += c2
							c2 = mem64[stack + frame.col1]
							c1 += c2
							c1 = mem8[plain + c1]
							mem8[a0 + out_len] = c1
							out_len += 1

							c1 = mem64[stack + frame.r2]
							c2 = c1
							c2 <<= 2
							c1 += c2
							c2 = mem64[stack + frame.col2]
							c1 += c2
							c1 = mem8[plain + c1]
							mem8[a0 + out_len] = c1
							out_len += 1
						end
					end
				end
			end

			c1 = mem64[stack + frame.ok]
			if c1 == 0 then
				rv0 = 0
				rv1 = 0
			else
				rv0 = out_len
				rv1 = 1
			end
		end
		ret
	end

// _hill_2x2_apply(src, len, dst, mat4_mod26) -> bool
align 16
_hill_2x2_apply:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, mat @ abi.s3, ok @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(x0v: u64, x1v: u64, base0: u64, base1: u64), align 16
			src = a0
			len = a1
			dst = a2
			mat = a3
			ok = 1

			t0 = len
			t0 &= 1
			if t0 ~= 0 then
				ok = 0
			else
				while len ~= 0 do
					t0 = mem8[src]
					if t0 >=u 65 then
						if t0 <=u 90 then
							t1 = 65
						else
							if t0 >=u 97 then
								if t0 <=u 122 then
									t1 = 97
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
					mem64[stack + frame.base0] = t1
					t0 -= t1
					mem64[stack + frame.x0v] = t0

					t0 = mem8[src + 1]
					if t0 >=u 65 then
						if t0 <=u 90 then
							t1 = 65
						else
							if t0 >=u 97 then
								if t0 <=u 122 then
									t1 = 97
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
					mem64[stack + frame.base1] = t1
					t0 -= t1
					mem64[stack + frame.x1v] = t0

					// y0 = (m00*x0 + m01*x1) % 26
					t0 = mem8[mat + 0]
					t1 = mem64[stack + frame.x0v]
					t0 *= t1
					a0 = mem8[mat + 1]
					t1 = mem64[stack + frame.x1v]
					a0 *= t1
					a0 += t0
					invoke _mod26_small
					t0 = rv
					t1 = mem64[stack + frame.base0]
					t0 += t1
					mem8[dst] = t0

					// y1 = (m10*x0 + m11*x1) % 26
					t0 = mem8[mat + 2]
					t1 = mem64[stack + frame.x0v]
					t0 *= t1
					a0 = mem8[mat + 3]
					t1 = mem64[stack + frame.x1v]
					a0 *= t1
					a0 += t0
					invoke _mod26_small
					t0 = rv
					t1 = mem64[stack + frame.base1]
					t0 += t1
					mem8[dst + 1] = t0

					src += 2
					dst += 2
					len -= 2
				end
			end
			rv = ok
		end
		ret
	end

align 16
hill_encrypt_2x2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, m_p @ abi.s3, det @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m4: u8[8]), align 16
			src = a0
			len = a1
			dst = a2
			if a3 == 0 then
				rv = 0
			else
				addr_stack @m_p, frame.m4
				// Reduce mat4 entries mod 26
				det = 0
				while det <u 4 do
					a0 = mem8[a3 + det]
					invoke _mod26_small
					mem8[m_p + det] = rv
					det += 1
				end

				// det = (m00*m11 + 26*26 - m01*m10) % 26
				t0 = mem8[m_p + 0]
				t1 = mem8[m_p + 3]
				t0 *= t1
				det = t0
				det += 676
				t0 = mem8[m_p + 1]
				t1 = mem8[m_p + 2]
				t0 *= t1
				det -= t0
				a0 = det
				invoke _mod26_small
				addr.near @t0, _inv26
				t1 = mem8[t0 + rv]
				if t1 == 0 then
					rv = 0
				else
					a0 = src
					a1 = len
					a2 = dst
					a3 = m_p
					invoke _hill_2x2_apply
				end
			end
		end
		ret
	end

align 16
hill_decrypt_2x2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, inv_p @ abi.s3, inv_det @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m4: u8[8], inv4: u8[8]), align 16
			src = a0
			len = a1
			dst = a2
			if a3 == 0 then
				rv = 0
			else
				addr_stack @inv_p, frame.m4
				inv_det = 0
				while inv_det <u 4 do
					a0 = mem8[a3 + inv_det]
					invoke _mod26_small
					mem8[inv_p + inv_det] = rv
					inv_det += 1
				end

				t0 = mem8[inv_p + 0]
				t1 = mem8[inv_p + 3]
				t0 *= t1
				inv_det = t0
				inv_det += 676
				t0 = mem8[inv_p + 1]
				t1 = mem8[inv_p + 2]
				t0 *= t1
				inv_det -= t0
				a0 = inv_det
				invoke _mod26_small
				addr.near @t0, _inv26
				inv_det = mem8[t0 + rv]
				if inv_det == 0 then
					rv = 0
				else
					// inv00 = (m11 * inv_det) % 26
					a0 = mem8[inv_p + 3]
					a0 *= inv_det
					invoke _mod26_small
					addr_stack @t0, frame.inv4
					mem8[t0 + 0] = rv

					// inv01 = ((26 - m01) * inv_det) % 26
					a0 = 26
					t1 = mem8[inv_p + 1]
					a0 -= t1
					a0 *= inv_det
					invoke _mod26_small
					addr_stack @t0, frame.inv4
					mem8[t0 + 1] = rv

					// inv10 = ((26 - m10) * inv_det) % 26
					a0 = 26
					t1 = mem8[inv_p + 2]
					a0 -= t1
					a0 *= inv_det
					invoke _mod26_small
					addr_stack @t0, frame.inv4
					mem8[t0 + 2] = rv

					// inv11 = (m00 * inv_det) % 26
					a0 = mem8[inv_p + 0]
					a0 *= inv_det
					invoke _mod26_small
					addr_stack @inv_p, frame.inv4
					mem8[inv_p + 3] = rv

					a0 = src
					a1 = len
					a2 = dst
					a3 = inv_p
					invoke _hill_2x2_apply
				end
			end
		end
		ret
	end

// _hill_3x3_inv(mat9: *const u8, inv9: *u8) -> bool
// Computes exact adjugate * det^-1 mod 26 into inv9 (also returns 0 if non-invertible).
align 16
_hill_3x3_inv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let rv @ abi.ret0
		let m_p @ abi.s0, inv_p @ abi.s1, c_p @ abi.s2, inv_det @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m9: u8[16], cof9: u8[16]), align 16
			inv_p = a1
			addr_stack @m_p, frame.m9
			addr_stack @c_p, frame.cof9

			// Reduce m9 mod 26
			idx = 0
			while idx <u 9 do
				t0 = mem8[a0 + idx]
				while t0 >=u 26 do
					t0 -= 26
				end
				mem8[m_p + idx] = t0
				idx += 1
			end

			// C00 = +(m4*m8 - m5*m7) mod 26
			t0 = mem8[m_p + 4]
			t1 = mem8[m_p + 8]
			t0 *= t1
			a0 = t0
			a0 += 676
			t0 = mem8[m_p + 5]
			t1 = mem8[m_p + 7]
			t0 *= t1
			a0 -= t0
			invoke _mod26_small
			mem8[c_p + 0] = rv

			// C01 = -(m3*m8 - m5*m6) = (m5*m6 - m3*m8) mod 26
			t0 = mem8[m_p + 5]
			t1 = mem8[m_p + 6]
			t0 *= t1
			a0 = t0
			a0 += 676
			t0 = mem8[m_p + 3]
			t1 = mem8[m_p + 8]
			t0 *= t1
			a0 -= t0
			invoke _mod26_small
			mem8[c_p + 1] = rv

			// C02 = +(m3*m7 - m4*m6) mod 26
			t0 = mem8[m_p + 3]
			t1 = mem8[m_p + 7]
			t0 *= t1
			a0 = t0
			a0 += 676
			t0 = mem8[m_p + 4]
			t1 = mem8[m_p + 6]
			t0 *= t1
			a0 -= t0
			invoke _mod26_small
			mem8[c_p + 2] = rv

			// det = (m0*C00 + m1*C01 + m2*C02) mod 26
			t0 = mem8[m_p + 0]
			t1 = mem8[c_p + 0]
			t0 *= t1
			a0 = t0
			t0 = mem8[m_p + 1]
			t1 = mem8[c_p + 1]
			t0 *= t1
			a0 += t0
			t0 = mem8[m_p + 2]
			t1 = mem8[c_p + 2]
			t0 *= t1
			a0 += t0
			invoke _mod26_small
			addr.near @t0, _inv26
			inv_det = mem8[t0 + rv]
			if inv_det == 0 then
				rv = 0
			else
				// C10 = -(m1*m8 - m2*m7) = (m2*m7 - m1*m8) mod 26
				t0 = mem8[m_p + 2]
				t1 = mem8[m_p + 7]
				t0 *= t1
				a0 = t0
				a0 += 676
				t0 = mem8[m_p + 1]
				t1 = mem8[m_p + 8]
				t0 *= t1
				a0 -= t0
				invoke _mod26_small
				mem8[c_p + 3] = rv

				// C11 = +(m0*m8 - m2*m6) mod 26
				t0 = mem8[m_p + 0]
				t1 = mem8[m_p + 8]
				t0 *= t1
				a0 = t0
				a0 += 676
				t0 = mem8[m_p + 2]
				t1 = mem8[m_p + 6]
				t0 *= t1
				a0 -= t0
				invoke _mod26_small
				mem8[c_p + 4] = rv

				// C12 = -(m0*m7 - m1*m6) = (m1*m6 - m0*m7) mod 26
				t0 = mem8[m_p + 1]
				t1 = mem8[m_p + 6]
				t0 *= t1
				a0 = t0
				a0 += 676
				t0 = mem8[m_p + 0]
				t1 = mem8[m_p + 7]
				t0 *= t1
				a0 -= t0
				invoke _mod26_small
				mem8[c_p + 5] = rv

				// C20 = +(m1*m5 - m2*m4) mod 26
				t0 = mem8[m_p + 1]
				t1 = mem8[m_p + 5]
				t0 *= t1
				a0 = t0
				a0 += 676
				t0 = mem8[m_p + 2]
				t1 = mem8[m_p + 4]
				t0 *= t1
				a0 -= t0
				invoke _mod26_small
				mem8[c_p + 6] = rv

				// C21 = -(m0*m5 - m2*m3) = (m2*m3 - m0*m5) mod 26
				t0 = mem8[m_p + 2]
				t1 = mem8[m_p + 3]
				t0 *= t1
				a0 = t0
				a0 += 676
				t0 = mem8[m_p + 0]
				t1 = mem8[m_p + 5]
				t0 *= t1
				a0 -= t0
				invoke _mod26_small
				mem8[c_p + 7] = rv

				// C22 = +(m0*m4 - m1*m3) mod 26
				t0 = mem8[m_p + 0]
				t1 = mem8[m_p + 4]
				t0 *= t1
				a0 = t0
				a0 += 676
				t0 = mem8[m_p + 1]
				t1 = mem8[m_p + 3]
				t0 *= t1
				a0 -= t0
				invoke _mod26_small
				mem8[c_p + 8] = rv

				// inv[r*3 + c] = (cof[c*3 + r] * inv_det) mod 26 (transpose!)
				// r=0: c=0..2 -> cof[0], cof[3], cof[6]
				a0 = mem8[c_p + 0]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 0] = rv

				a0 = mem8[c_p + 3]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 1] = rv

				a0 = mem8[c_p + 6]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 2] = rv

				// r=1: cof[1], cof[4], cof[7]
				a0 = mem8[c_p + 1]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 3] = rv

				a0 = mem8[c_p + 4]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 4] = rv

				a0 = mem8[c_p + 7]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 5] = rv

				// r=2: cof[2], cof[5], cof[8]
				a0 = mem8[c_p + 2]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 6] = rv

				a0 = mem8[c_p + 5]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 7] = rv

				a0 = mem8[c_p + 8]
				a0 *= inv_det
				invoke _mod26_small
				mem8[inv_p + 8] = rv

				rv = 1
			end
		end
		ret
	end

// _hill_3x3_apply(src, len, dst, mat9_mod26) -> bool
align 16
_hill_3x3_apply:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, mat @ abi.s3, ok @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(xv: u64[3], bv: u64[3]), align 16
			src = a0
			len = a1
			dst = a2
			mat = a3
			ok = 1

			while len ~= 0 do
				if len <u 3 then
					ok = 0
					break
				end
				// Parse 3 alpha bytes
				a1 = 0
				while a1 <u 3 do
					t0 = mem8[src + a1]
					if t0 >=u 65 then
						if t0 <=u 90 then
							t1 = 65
						else
							if t0 >=u 97 then
								if t0 <=u 122 then
									t1 = 97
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
					addr_stack @a2, frame.bv
					mem64[a2 + a1 * 8] = t1
					t0 -= t1
					addr_stack @a2, frame.xv
					mem64[a2 + a1 * 8] = t0
					a1 += 1
				end
				if ok == 0 then
					break
				end

				// Compute 3 output rows
				a1 = 0
				while a1 <u 3 do
					// row_off = a1 * 3
					a2 = a1
					a2 <<= 1
					a2 += a1

					addr_stack @a3, frame.xv
					t0 = mem8[mat + a2]
					t1 = mem64[a3 + 0]
					t0 *= t1
					a0 = t0

					a2 += 1
					t0 = mem8[mat + a2]
					t1 = mem64[a3 + 8]
					t0 *= t1
					a0 += t0

					a2 += 1
					t0 = mem8[mat + a2]
					t1 = mem64[a3 + 16]
					t0 *= t1
					a0 += t0

					// Save a1 across _mod26_small? _mod26_small only clobbers arg0, t0!
					invoke _mod26_small
					addr_stack @a3, frame.bv
					t0 = mem64[a3 + a1 * 8]
					t0 += rv
					mem8[dst + a1] = t0

					a1 += 1
				end

				src += 3
				dst += 3
				len -= 3
			end
			rv = ok
		end
		ret
	end

align 16
hill_encrypt_3x3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, m_p @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m9: u8[16], tmp9: u8[16]), align 16
			src = a0
			len = a1
			dst = a2
			if a3 == 0 then
				rv = 0
			else
				addr_stack @m_p, frame.m9
				idx = 0
				while idx <u 9 do
					t0 = mem8[a3 + idx]
					while t0 >=u 26 do
						t0 -= 26
					end
					mem8[m_p + idx] = t0
					idx += 1
				end
				// Validate invertibility mod 26
				a0 = m_p
				addr_stack @a1, frame.tmp9
				invoke _hill_3x3_inv
				if rv ~= 0 then
					a0 = src
					a1 = len
					a2 = dst
					a3 = m_p
					invoke _hill_3x3_apply
				end
			end
		end
		ret
	end

align 16
hill_decrypt_3x3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, inv_p @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(inv9: u8[16]), align 16
			src = a0
			len = a1
			dst = a2
			if a3 == 0 then
				rv = 0
			else
				addr_stack @inv_p, frame.inv9
				a0 = a3
				a1 = inv_p
				invoke _hill_3x3_inv
				if rv ~= 0 then
					a0 = src
					a1 = len
					a2 = dst
					a3 = inv_p
					invoke _hill_3x3_apply
				end
			end
		end
		ret
	end
end
