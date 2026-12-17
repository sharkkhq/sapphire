// WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY
// std/crypto/classical/lorenz.asm — Layer 1: Authentic WWII Lorenz SZ40/42 (Tunny) Cipher
// 12-wheel teleprinter stream cipher: Chi (41,31,29,26,23), Psi (43,47,51,53,59),
// Mu (61,37) = 501 pins total, with authentic mu61/mu37 psi-gating & ITA2 Baudot helpers.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero global mutable state).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: rodata, text

module_version 1, 0, 0

TOTAL_PINS = 501
WHEEL_COUNT = 12

// ============================================================================
// Structs (C layout)
// ============================================================================

struct LorenzState, layout=c
	pins: u8[501]	// +0    501 pin bits (0 or 1): chi[0..4], psi[0..4], mu61, mu37
	pos:  u8[12]	// +501  current wheel positions (0..wheel_len[i]-1)
	_pad: u8[7]	// +513  alignment padding
end
assert LorenzState.SIZE == 520
assert LorenzState.pins == 0
assert LorenzState.pos == 501

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *LorenzState, pins501: *const u8, pos12: *const u8): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function process_5bit(st: *LorenzState, src: *const u8, len: usize, dst: *u8)
contract process_5bit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function ascii_to_ita2(ch: u8): u8
contract ascii_to_ita2
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function ita2_to_ascii(code: u8): u8
contract ita2_to_ascii
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Historical Wheel Lengths, Offsets, & ITA2 Baudot Tables
// ============================================================================

region rodata, align=16

// Chi(41,31,29,26,23), Psi(43,47,51,53,59), Mu(61,37)
_wheel_lens:
	byte 41, 31, 29, 26, 23, 43, 47, 51, 53, 59, 61, 37

	// Starting offset of each wheel inside pins[501] (12 x u16)
	align 2
_wheel_offs:
	word 0, 41, 72, 101, 127, 150, 193, 240, 291, 344, 403, 464

	// ITA2 Letters-shift 5-bit code (0..31) -> ASCII
_ita2_to_ascii_tbl:
	byte 0, 69, 10, 65, 32, 83, 73, 85
	byte 13, 68, 82, 74, 78, 70, 67, 75
	byte 84, 90, 76, 87, 72, 89, 80, 81
	byte 79, 66, 71, 27, 77, 88, 86, 31

	// ASCII 'A'..'Z' (0..25) -> ITA2 5-bit code
_alpha_to_ita2_tbl:
	byte 3, 25, 14, 9, 1, 13, 26, 20, 6, 11, 15, 18, 28
	byte 12, 24, 22, 23, 10, 5, 16, 7, 30, 19, 29, 21, 17
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

align 16
init:
	do
		let st_in @ abi.arg0, pins @ abi.arg1, pos @ abi.arg2, rv @ abi.ret0
		let idx @ abi.t0, v @ abi.t1, tbl @ abi.arg3, st @ abi.s0, dst_p @ abi.s1

		frame save abi.s0, abi.s1, align 16
			st = st_in
			if st == 0 then
				rv = 0
			else
				if pins == 0 then
					rv = 0
				else
					if pos == 0 then
						rv = 0
					else
						// Validate initial wheel positions against exact historical lengths
						addr.near @tbl, _wheel_lens
						idx = 0
						rv = 1
						while idx <u 12 do
							v = mem8[pos + idx]
							dst_p = mem8[tbl + idx]
							if v >=u dst_p then
								rv = 0
								break
							end
							idx += 1
						end

						if rv ~= 0 then
							// Copy 501 pins (normalized to 0/1)
							idx = 0
							while idx <u 501 do
								v = mem8[pins + idx]
								v &= 1
								mem8[st + idx] = v
								idx += 1
							end

							// Copy 12 positions
							dst_p = st
							dst_p += LorenzState.pos
							idx = 0
							while idx <u 12 do
								v = mem8[pos + idx]
								mem8[dst_p + idx] = v
								idx += 1
							end
						end
					end
				end
			end
		end
		ret
	end

align 16
process_5bit:
	do
		let st_in @ abi.arg0, src_in @ abi.arg1, len_in @ abi.arg2, dst_in @ abi.arg3
		let st @ abi.s0, src @ abi.s1, len @ abi.s2, dst @ abi.s3, offs @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, k @ abi.arg0, acc @ abi.arg1, tmp @ abi.arg2, lens @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos_p: u64), align 16
			st = st_in
			src = src_in
			len = len_in
			dst = dst_in
			addr.near @offs, _wheel_offs
			addr.near @lens, _wheel_lens
			tmp = st
			tmp += LorenzState.pos
			mem64[stack + frame.pos_p] = tmp

			while len ~= 0 do
				// 1. Compute 5-bit keystream = chi_bits ^ psi_bits (k = 4 down to 0 so bit k is wheel k)
				acc = 0
				k = 5
				repeat
					k -= 1
					acc <<= 1
					// chi[k]
					t0 = mem16[offs + k * 2]
					tmp = mem64[stack + frame.pos_p]
					t1 = mem8[tmp + k]
					t0 += t1
					t0 = mem8[st + t0]
					// psi[k] (wheel index k + 5)
					tmp = k
					tmp += 5
					t1 = mem16[offs + tmp * 2]
					tmp = mem64[stack + frame.pos_p]
					tmp += 5
					tmp = mem8[tmp + k]
					t1 += tmp
					t1 = mem8[st + t1]
					t0 ~= t1
					t0 &= 1
					acc |= t0
				until k == 0

				// 2. XOR 5-bit symbol
				t0 = mem8[src]
				t0 ~= acc
				t0 &= 31
				mem8[dst] = t0

				// 3. Read current motor wheel pins BEFORE stepping
				// mu61 = wheel 10 (offset 403), mu37 = wheel 11 (offset 464)
				tmp = mem64[stack + frame.pos_p]
				t0 = mem8[tmp + 10]
				t0 += 403
				acc = mem8[st + t0]	// mu61_bit

				t0 = mem8[tmp + 11]
				t0 += 464
				k = mem8[st + t0]	// mu37_bit (gates psi wheels!)

				// 4. Always step Chi wheels 0..4
				t1 = 0
				while t1 <u 5 do
					tmp = mem64[stack + frame.pos_p]
					t0 = mem8[tmp + t1]
					t0 += 1
					tmp = mem8[lens + t1]
					if t0 == tmp then
						t0 = 0
					end
					tmp = mem64[stack + frame.pos_p]
					mem8[tmp + t1] = t0
					t1 += 1
				end

				// 5. Always step mu61 (wheel 10, len 61)
				tmp = mem64[stack + frame.pos_p]
				t0 = mem8[tmp + 10]
				t0 += 1
				if t0 == 61 then
					t0 = 0
				end
				mem8[tmp + 10] = t0

				// 6. Step mu37 (wheel 11, len 37) iff mu61_bit == 1
				if acc ~= 0 then
					t0 = mem8[tmp + 11]
					t0 += 1
					if t0 == 37 then
						t0 = 0
					end
					mem8[tmp + 11] = t0
				end

				// 7. Step Psi wheels 5..9 iff mu37_bit == 1
				if k ~= 0 then
					t1 = 5
					while t1 <u 10 do
						tmp = mem64[stack + frame.pos_p]
						t0 = mem8[tmp + t1]
						t0 += 1
						tmp = mem8[lens + t1]
						if t0 == tmp then
							t0 = 0
						end
						tmp = mem64[stack + frame.pos_p]
						mem8[tmp + t1] = t0
						t1 += 1
					end
				end

				src += 1
				dst += 1
				len -= 1
			end
		end
		ret
	end

align 16
ascii_to_ita2:
	do
		let chr @ abi.arg0, rv @ abi.ret0, tbl @ abi.t0, tmp @ abi.t1
		chr &= 0xff
		if chr >=u 97 then
			if chr <=u 122 then
				chr -= 32
			end
		end
		if chr >=u 65 then
			if chr <=u 90 then
				chr -= 65
				addr.near @tbl, _alpha_to_ita2_tbl
				rv = mem8[tbl + chr]
				ret
			end
		end
		tmp = 255
		if chr == 0 then
			tmp = 0
		end
		if chr == 10 then
			tmp = 2
		end
		if chr == 32 then
			tmp = 4
		end
		if chr == 13 then
			tmp = 8
		end
		if chr == 27 then
			tmp = 27
		end
		if chr == 31 then
			tmp = 31
		end
		rv = tmp
		ret
	end

align 16
ita2_to_ascii:
	do
		let code @ abi.arg0, rv @ abi.ret0, tbl @ abi.t0
		code &= 0xff
		if code >=u 32 then
			rv = 0
		else
			addr.near @tbl, _ita2_to_ascii_tbl
			rv = mem8[tbl + code]
		end
		ret
	end
end
