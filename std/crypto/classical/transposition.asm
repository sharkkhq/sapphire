// WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY
// std/crypto/classical/transposition.asm — Layer 1: Classical Transposition & ADFGVX Ciphers
// Provides Rail Fence, Scytale, Columnar Transposition, and WWI German ADFGVX (6x6 + columnar).
// Dependencies: none (zero OS, zero syscalls, zero heap, zero global mutable state).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: rodata, text

module_version 1, 0, 0

// ============================================================================
// Parameter Structs (C layout)
// ============================================================================

struct RailParams, layout=c
	src:   u64	// +0   *const u8
	len:   u64	// +8   usize
	dst:   u64	// +16  *u8
	rails: u64	// +24  usize (rails >= 2 for rail_fence; faces >= 1 for scytale)
end
assert RailParams.SIZE == 32
assert RailParams.src == 0
assert RailParams.len == 8
assert RailParams.dst == 16
assert RailParams.rails == 24

struct ColumnarParams, layout=c
	src:     u64	// +0   *const u8
	len:     u64	// +8   usize
	dst:     u64	// +16  *u8
	key:     u64	// +24  *const u8
	key_len: u64	// +32  usize
end
assert ColumnarParams.SIZE == 40
assert ColumnarParams.src == 0
assert ColumnarParams.len == 8
assert ColumnarParams.dst == 16
assert ColumnarParams.key == 24
assert ColumnarParams.key_len == 32

struct AdfgvxParams, layout=c
	src:     u64	// +0   *const u8
	len:     u64	// +8   usize
	dst:     u64	// +16  *u8
	dst_cap: u64	// +24  usize
	grid36:  u64	// +32  *const u8 (36-byte 6x6 Polybius grid over A-Z, 0-9)
	key:     u64	// +40  *const u8 (columnar transposition key)
	key_len: u64	// +48  usize
end
assert AdfgvxParams.SIZE == 56
assert AdfgvxParams.src == 0
assert AdfgvxParams.len == 8
assert AdfgvxParams.dst == 16
assert AdfgvxParams.dst_cap == 24
assert AdfgvxParams.grid36 == 32
assert AdfgvxParams.key == 40
assert AdfgvxParams.key_len == 48

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function rail_fence_encrypt(p: *const RailParams): bool
contract rail_fence_encrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function rail_fence_decrypt(p: *const RailParams): bool
contract rail_fence_decrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function scytale_encrypt(p: *const RailParams): bool
contract scytale_encrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function scytale_decrypt(p: *const RailParams): bool
contract scytale_decrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function columnar_encrypt(p: *const ColumnarParams): bool
contract columnar_encrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function columnar_decrypt(p: *const ColumnarParams): bool
contract columnar_decrypt
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function adfgvx_encrypt(p: *const AdfgvxParams): (usize, bool)
contract adfgvx_encrypt
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function adfgvx_decrypt(p: *const AdfgvxParams): (usize, bool)
contract adfgvx_decrypt
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _udivmod64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _col_offset
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

contract _adfgvx_sym_idx
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Read-Only Tables
// ============================================================================

region rodata, align=16

_adfgvx_alpha:
	byte 65, 68, 70, 71, 86, 88	// "ADFGVX"
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _udivmod64(num: u64, den: u64) -> (ret0=quotient, ret1=remainder)
align 16
_udivmod64:
	do
		let num_in @ abi.arg0, den_in @ abi.arg1
		let q @ abi.s0, r @ abi.s1, num @ abi.arg2, den @ abi.arg3
		let count @ abi.t0, bit @ abi.t1
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, align 16
			num = num_in
			den = den_in
			q = 0
			r = 0
			count = 64
			repeat
				count -= 1
				r <<= 1
				bit = num
				bit >>= 63
				r |= bit
				num <<= 1
				q <<= 1
				if r >=u den then
					r -= den
					q |= 1
				end
			until count == 0
			rv0 = q
			rv1 = r
		end
		ret
	end

// _col_offset(key: *const u8, key_len: usize, sub_len: usize, col: usize) -> usize
// Computes the starting byte offset of column `col` in the sorted columnar output.
align 16
_col_offset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let key @ abi.s0, klen @ abi.s1, full_rows @ abi.s2, rem @ abi.s3, col @ abi.s4
		let j @ abi.t0, acc @ abi.t1, target_ch @ abi.arg2, cur_ch @ abi.arg3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			key = a0
			klen = a1
			col = a3

			a0 = a2
			a1 = klen
			invoke _udivmod64
			full_rows = rv0
			rem = rv1

			target_ch = mem8[key + col]
			acc = 0
			j = 0
			while j <u klen do
				cur_ch = mem8[key + j]
				if cur_ch <u target_ch then
					acc += full_rows
					if j <u rem then
						acc += 1
					end
				else
					if cur_ch == target_ch then
						if j <u col then
							acc += full_rows
							if j <u rem then
								acc += 1
							end
						end
					end
				end
				j += 1
			end
			rv0 = acc
		end
		ret
	end

// _adfgvx_sym_idx(ch: u8) -> u64 (0..5 for A,D,F,G,V,X case-insensitive; 255 if invalid)
align 16
_adfgvx_sym_idx:
	do
		let c @ abi.arg0, rv @ abi.ret0, tmp @ abi.t0
		if c >=u 97 then
			if c <=u 122 then
				c -= 32
			end
		end
		tmp = 255
		if c == 65 then
			tmp = 0
		end
		if c == 68 then
			tmp = 1
		end
		if c == 70 then
			tmp = 2
		end
		if c == 71 then
			tmp = 3
		end
		if c == 86 then
			tmp = 4
		end
		if c == 88 then
			tmp = 5
		end
		rv = tmp
		ret
	end

align 16
rail_fence_encrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, rails @ abi.s3, out_idx @ abi.s4
		let r @ abi.t0, pos @ abi.t1, step1 @ abi.arg1, step2 @ abi.arg2, toggle @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + RailParams.src]
				len = mem64[a0 + RailParams.len]
				dst = mem64[a0 + RailParams.dst]
				rails = mem64[a0 + RailParams.rails]
				if rails <u 2 then
					rv = 0
				else
					out_idx = 0
					r = 0
					while r <u rails do
						pos = r
						step2 = r
						step2 <<= 1
						step1 = rails
						step1 -= 1
						step1 <<= 1
						step1 -= step2
						toggle = 0
						while pos <u len do
							a0 = mem8[src + pos]
							mem8[dst + out_idx] = a0
							out_idx += 1
							if step1 == 0 then
								pos += step2
							else
								if step2 == 0 then
									pos += step1
								else
									if toggle == 0 then
										pos += step1
										toggle = 1
									else
										pos += step2
										toggle = 0
									end
								end
							end
						end
						r += 1
					end
					rv = 1
				end
			end
		end
		ret
	end

align 16
rail_fence_decrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, rails @ abi.s3, in_idx @ abi.s4
		let r @ abi.t0, pos @ abi.t1, step1 @ abi.arg1, step2 @ abi.arg2, toggle @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + RailParams.src]
				len = mem64[a0 + RailParams.len]
				dst = mem64[a0 + RailParams.dst]
				rails = mem64[a0 + RailParams.rails]
				if rails <u 2 then
					rv = 0
				else
					in_idx = 0
					r = 0
					while r <u rails do
						pos = r
						step2 = r
						step2 <<= 1
						step1 = rails
						step1 -= 1
						step1 <<= 1
						step1 -= step2
						toggle = 0
						while pos <u len do
							a0 = mem8[src + in_idx]
							mem8[dst + pos] = a0
							in_idx += 1
							if step1 == 0 then
								pos += step2
							else
								if step2 == 0 then
									pos += step1
								else
									if toggle == 0 then
										pos += step1
										toggle = 1
									else
										pos += step2
										toggle = 0
									end
								end
							end
						end
						r += 1
					end
					rv = 1
				end
			end
		end
		ret
	end

align 16
scytale_encrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, cols @ abi.s3, out_idx @ abi.s4
		let col @ abi.t0, pos @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + RailParams.src]
				len = mem64[a0 + RailParams.len]
				dst = mem64[a0 + RailParams.dst]
				cols = mem64[a0 + RailParams.rails]
				if cols == 0 then
					rv = 0
				else
					out_idx = 0
					col = 0
					while col <u cols do
						pos = col
						while pos <u len do
							a0 = mem8[src + pos]
							mem8[dst + out_idx] = a0
							out_idx += 1
							pos += cols
						end
						col += 1
					end
					rv = 1
				end
			end
		end
		ret
	end

align 16
scytale_decrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, cols @ abi.s3, in_idx @ abi.s4
		let col @ abi.t0, pos @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + RailParams.src]
				len = mem64[a0 + RailParams.len]
				dst = mem64[a0 + RailParams.dst]
				cols = mem64[a0 + RailParams.rails]
				if cols == 0 then
					rv = 0
				else
					in_idx = 0
					col = 0
					while col <u cols do
						pos = col
						while pos <u len do
							a0 = mem8[src + in_idx]
							mem8[dst + pos] = a0
							in_idx += 1
							pos += cols
						end
						col += 1
					end
					rv = 1
				end
			end
		end
		ret
	end

align 16
columnar_encrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, key @ abi.s3, klen @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_idx: u64, rank: u64, prev_ch: u64, prev_col: u64, best_ch: u64, best_col: u64), align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + ColumnarParams.src]
				len = mem64[a0 + ColumnarParams.len]
				dst = mem64[a0 + ColumnarParams.dst]
				key = mem64[a0 + ColumnarParams.key]
				klen = mem64[a0 + ColumnarParams.key_len]

				if key == 0 then
					rv = 0
				else
					if klen == 0 then
						rv = 0
					else
						t0 = 0
						mem64[stack + frame.out_idx] = t0
						mem64[stack + frame.rank] = t0
						t0 = 0x100
						mem64[stack + frame.prev_ch] = t0
						t0 = 0
						mem64[stack + frame.prev_col] = t0

						t0 = mem64[stack + frame.rank]
						while t0 <u klen do
							t0 = 0x200
							mem64[stack + frame.best_ch] = t0
							t0 = 0
							mem64[stack + frame.best_col] = t0
							a1 = mem64[stack + frame.prev_ch]
							a2 = mem64[stack + frame.prev_col]

							t0 = 0
							while t0 <u klen do
								t1 = mem8[key + t0]
								a3 = 1
								if a1 ~= 0x100 then
									if t1 <u a1 then
										a3 = 0
									else
										if t1 == a1 then
											if t0 <=u a2 then
												a3 = 0
											end
										end
									end
								end
								if a3 ~= 0 then
									a3 = mem64[stack + frame.best_ch]
									if t1 <u a3 then
										mem64[stack + frame.best_ch] = t1
										mem64[stack + frame.best_col] = t0
									else
										if t1 == a3 then
											a3 = mem64[stack + frame.best_col]
											if t0 <u a3 then
												mem64[stack + frame.best_ch] = t1
												mem64[stack + frame.best_col] = t0
											end
										end
									end
								end
								t0 += 1
							end

							t0 = mem64[stack + frame.best_ch]
							mem64[stack + frame.prev_ch] = t0
							t1 = mem64[stack + frame.best_col]
							mem64[stack + frame.prev_col] = t1

							a1 = mem64[stack + frame.out_idx]
							while t1 <u len do
								a2 = mem8[src + t1]
								mem8[dst + a1] = a2
								a1 += 1
								t1 += klen
							end
							mem64[stack + frame.out_idx] = a1

							t0 = mem64[stack + frame.rank]
							t0 += 1
							mem64[stack + frame.rank] = t0
						end
						rv = 1
					end
				end
			end
		end
		ret
	end

align 16
columnar_decrypt:
	do
		let a0 @ abi.arg0, rv @ abi.ret0
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, key @ abi.s3, klen @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_idx: u64, rank: u64, prev_ch: u64, prev_col: u64, best_ch: u64, best_col: u64), align 16
			if a0 == 0 then
				rv = 0
			else
				src = mem64[a0 + ColumnarParams.src]
				len = mem64[a0 + ColumnarParams.len]
				dst = mem64[a0 + ColumnarParams.dst]
				key = mem64[a0 + ColumnarParams.key]
				klen = mem64[a0 + ColumnarParams.key_len]

				if key == 0 then
					rv = 0
				else
					if klen == 0 then
						rv = 0
					else
						t0 = 0
						mem64[stack + frame.in_idx] = t0
						mem64[stack + frame.rank] = t0
						t0 = 0x100
						mem64[stack + frame.prev_ch] = t0
						t0 = 0
						mem64[stack + frame.prev_col] = t0

						t0 = mem64[stack + frame.rank]
						while t0 <u klen do
							t0 = 0x200
							mem64[stack + frame.best_ch] = t0
							t0 = 0
							mem64[stack + frame.best_col] = t0
							a1 = mem64[stack + frame.prev_ch]
							a2 = mem64[stack + frame.prev_col]

							t0 = 0
							while t0 <u klen do
								t1 = mem8[key + t0]
								a3 = 1
								if a1 ~= 0x100 then
									if t1 <u a1 then
										a3 = 0
									else
										if t1 == a1 then
											if t0 <=u a2 then
												a3 = 0
											end
										end
									end
								end
								if a3 ~= 0 then
									a3 = mem64[stack + frame.best_ch]
									if t1 <u a3 then
										mem64[stack + frame.best_ch] = t1
										mem64[stack + frame.best_col] = t0
									else
										if t1 == a3 then
											a3 = mem64[stack + frame.best_col]
											if t0 <u a3 then
												mem64[stack + frame.best_ch] = t1
												mem64[stack + frame.best_col] = t0
											end
										end
									end
								end
								t0 += 1
							end

							t0 = mem64[stack + frame.best_ch]
							mem64[stack + frame.prev_ch] = t0
							t1 = mem64[stack + frame.best_col]
							mem64[stack + frame.prev_col] = t1

							a1 = mem64[stack + frame.in_idx]
							while t1 <u len do
								a2 = mem8[src + a1]
								mem8[dst + t1] = a2
								a1 += 1
								t1 += klen
							end
							mem64[stack + frame.in_idx] = a1

							t0 = mem64[stack + frame.rank]
							t0 += 1
							mem64[stack + frame.rank] = t0
						end
						rv = 1
					end
				end
			end
		end
		ret
	end

align 16
adfgvx_encrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let p @ abi.s0, sub_len @ abi.s1, idx @ abi.s2, row @ abi.s3, col @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_idx: u64, row_sym: u64, col_sym: u64, ok: u64), align 16
			p = a0
			t0 = 0
			mem64[stack + frame.ok] = t0
			sub_len = 0

			if p ~= 0 then
				t0 = mem64[p + AdfgvxParams.grid36]
				t1 = mem64[p + AdfgvxParams.key]
				a1 = mem64[p + AdfgvxParams.key_len]
				if t0 ~= 0 then
					if t1 ~= 0 then
						if a1 ~= 0 then
							// Pass 1: count valid chars present in grid36
							a2 = mem64[p + AdfgvxParams.src]
							a3 = mem64[p + AdfgvxParams.len]
							idx = 0
							while idx <u a3 do
								t1 = mem8[a2 + idx]
								if t1 >=u 97 then
									if t1 <=u 122 then
										t1 -= 32
									end
								end
								row = 0
								while row <u 36 do
									a1 = mem8[t0 + row]
									if a1 == t1 then
										sub_len += 2
										break
									end
									row += 1
								end
								idx += 1
							end

							a1 = mem64[p + AdfgvxParams.dst_cap]
							if sub_len <=u a1 then
								t0 = 1
								mem64[stack + frame.ok] = t0

								// Pass 2: substitute each char to 2 ADFGVX symbols and scatter via columnar offset
								t0 = 0
								mem64[stack + frame.src_idx] = t0
								idx = 0
								a3 = mem64[p + AdfgvxParams.len]
								while t0 <u a3 do
									a2 = mem64[p + AdfgvxParams.src]
									t1 = mem8[a2 + t0]
									t0 += 1
									mem64[stack + frame.src_idx] = t0

									if t1 >=u 97 then
										if t1 <=u 122 then
											t1 -= 32
										end
									end

									a2 = mem64[p + AdfgvxParams.grid36]
									row = 0
									while row <u 36 do
										a1 = mem8[a2 + row]
										if a1 == t1 then
											break
										end
										row += 1
									end

									if row <u 36 then
										col = 0
										while row >=u 6 do
											row -= 6
											col += 1
										end
										addr.near @a2, _adfgvx_alpha
										t0 = mem8[a2 + col]
										mem64[stack + frame.row_sym] = t0
										t0 = mem8[a2 + row]
										mem64[stack + frame.col_sym] = t0

										// Emit first symbol at logical index `idx`
										a0 = idx
										a1 = mem64[p + AdfgvxParams.key_len]
										invoke _udivmod64
										row = rv0
										col = rv1

										a0 = mem64[p + AdfgvxParams.key]
										a1 = mem64[p + AdfgvxParams.key_len]
										a2 = sub_len
										a3 = col
										invoke _col_offset
										t0 = rv0
										t0 += row
										a2 = mem64[p + AdfgvxParams.dst]
										t1 = mem64[stack + frame.row_sym]
										mem8[a2 + t0] = t1
										idx += 1

										// Emit second symbol at logical index `idx`
										a0 = idx
										a1 = mem64[p + AdfgvxParams.key_len]
										invoke _udivmod64
										row = rv0
										col = rv1

										a0 = mem64[p + AdfgvxParams.key]
										a1 = mem64[p + AdfgvxParams.key_len]
										a2 = sub_len
										a3 = col
										invoke _col_offset
										t0 = rv0
										t0 += row
										a2 = mem64[p + AdfgvxParams.dst]
										t1 = mem64[stack + frame.col_sym]
										mem8[a2 + t0] = t1
										idx += 1
									end
									t0 = mem64[stack + frame.src_idx]
									a3 = mem64[p + AdfgvxParams.len]
								end
							end
						end
					end
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				rv0 = 0
				rv1 = 0
			else
				rv0 = sub_len
				rv1 = 1
			end
		end
		ret
	end

align 16
adfgvx_decrypt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let p @ abi.s0, sub_len @ abi.s1, pair_idx @ abi.s2, row @ abi.s3, col @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_len: u64, r_idx: u64, ok: u64), align 16
			p = a0
			t0 = 0
			mem64[stack + frame.ok] = t0
			mem64[stack + frame.out_len] = t0

			if p ~= 0 then
				sub_len = mem64[p + AdfgvxParams.len]
				t0 = sub_len
				t0 &= 1
				if t0 == 0 then
					t0 = mem64[p + AdfgvxParams.grid36]
					t1 = mem64[p + AdfgvxParams.key]
					a1 = mem64[p + AdfgvxParams.key_len]
					if t0 ~= 0 then
						if t1 ~= 0 then
							if a1 ~= 0 then
								t0 = sub_len
								t0 >>= 1
								a1 = mem64[p + AdfgvxParams.dst_cap]
								if t0 <=u a1 then
									mem64[stack + frame.out_len] = t0
									t1 = 1
									mem64[stack + frame.ok] = t1

									pair_idx = 0
									t1 = mem64[stack + frame.out_len]
									while pair_idx <u t1 do
										// Logical index 2*pair_idx
										a0 = pair_idx
										a0 <<= 1
										a1 = mem64[p + AdfgvxParams.key_len]
										invoke _udivmod64
										row = rv0
										col = rv1

										a0 = mem64[p + AdfgvxParams.key]
										a1 = mem64[p + AdfgvxParams.key_len]
										a2 = sub_len
										a3 = col
										invoke _col_offset
										t0 = rv0
										t0 += row
										a2 = mem64[p + AdfgvxParams.src]
										a0 = mem8[a2 + t0]
										invoke _adfgvx_sym_idx
										if rv0 == 255 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end
										mem64[stack + frame.r_idx] = rv0

										// Logical index 2*pair_idx + 1
										a0 = pair_idx
										a0 <<= 1
										a0 += 1
										a1 = mem64[p + AdfgvxParams.key_len]
										invoke _udivmod64
										row = rv0
										col = rv1

										a0 = mem64[p + AdfgvxParams.key]
										a1 = mem64[p + AdfgvxParams.key_len]
										a2 = sub_len
										a3 = col
										invoke _col_offset
										t0 = rv0
										t0 += row
										a2 = mem64[p + AdfgvxParams.src]
										a0 = mem8[a2 + t0]
										invoke _adfgvx_sym_idx
										if rv0 == 255 then
											t0 = 0
											mem64[stack + frame.ok] = t0
											break
										end

										// grid_pos = r_idx * 6 + c_idx
										t0 = mem64[stack + frame.r_idx]
										t1 = t0
										t1 <<= 1
										t0 <<= 2
										t0 += t1
										t0 += rv0
										a2 = mem64[p + AdfgvxParams.grid36]
										t1 = mem8[a2 + t0]
										a2 = mem64[p + AdfgvxParams.dst]
										mem8[a2 + pair_idx] = t1

										pair_idx += 1
										t1 = mem64[stack + frame.out_len]
									end
								end
							end
						end
					end
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				rv0 = 0
				rv1 = 0
			else
				rv0 = mem64[stack + frame.out_len]
				rv1 = 1
			end
		end
		ret
	end
end
