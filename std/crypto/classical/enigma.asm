// WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY
// std/crypto/classical/enigma.asm — Layer 1: Authentic Historical Enigma I / M3 / M4 (Kriegsmarine)
// Exact historical Rotors I-VIII + Beta/Gamma, UKW-A/B/C/B-Thin/C-Thin, plugboard,
// ring settings (Ringstellung), and authentic middle-rotor double-stepping anomaly.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero global mutable state).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28 / x18).
// Regions: rodata, text

module_version 1, 0, 0

// Rotor IDs
enum Rotor
	I = 0
	II
	III
	IV
	V
	VI
	VII
	VIII
	BETA
	GAMMA
end

// Reflector IDs
enum Reflector
	UKW_A = 0
	UKW_B
	UKW_C
	UKW_B_THIN
	UKW_C_THIN
end

// ============================================================================
// Structs (C layout)
// ============================================================================

struct EnigmaConfig, layout=c
	rotors:    u8[4]	// +0   [L, M, R, _] for M3; [Greek, L, M, R] for M4
	rings:     u8[4]	// +4   Ringstellung 0..25
	pos:       u8[4]	// +8   Initial window positions 0..25
	reflector: u8		// +12  UKW_A..UKW_C_THIN (0..4)
	is_m4:     u8		// +13  0 = 3-rotor (Enigma I/M3), 1 = 4-rotor (M4)
	_pad:      u8[2]	// +14  padding
	plugboard: u8[26]	// +16  Steckerbrett involution 0..25 (all-zero = identity)
end
assert EnigmaConfig.SIZE == 42
assert EnigmaConfig.rotors == 0
assert EnigmaConfig.rings == 4
assert EnigmaConfig.pos == 8
assert EnigmaConfig.reflector == 12
assert EnigmaConfig.is_m4 == 13
assert EnigmaConfig.plugboard == 16

struct EnigmaState, layout=c
	fwd:    u8[104]	// +0    4 x 26 forward rotor wirings (0..25)
	inv:    u8[104]	// +104  4 x 26 inverse rotor wirings (0..25)
	ukw:    u8[26]	// +208  reflector wiring (0..25)
	plug:   u8[26]	// +234  plugboard permutation (0..25)
	pos:    u8[4]	// +260  current rotor positions (0..25)
	rings:  u8[4]	// +264  ring settings (0..25)
	notch1: u8[4]	// +268  primary turnover notch (0..25, 255=none)
	notch2: u8[4]	// +272  secondary turnover notch (0..25, 255=none)
	is_m4:  u8		// +276  0 = 3-rotor, 1 = 4-rotor
	_pad:   u8[3]	// +277  padding
end
assert EnigmaState.SIZE == 280
assert EnigmaState.fwd == 0
assert EnigmaState.inv == 104
assert EnigmaState.ukw == 208
assert EnigmaState.plug == 234
assert EnigmaState.pos == 260
assert EnigmaState.rings == 264
assert EnigmaState.notch1 == 268
assert EnigmaState.notch2 == 272
assert EnigmaState.is_m4 == 276

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *EnigmaState, cfg: *const EnigmaConfig): bool
contract init
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function step_and_crypt_char(st: *EnigmaState, ch: u8): u8
contract step_and_crypt_char
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function process(st: *EnigmaState, src: *const u8, len: usize, dst: *u8)
contract process
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Historical Wiring & Notch Tables (0..25)
// ============================================================================

region rodata, align=16

// 10 rotors x 26 bytes = 260 bytes (ASCII 'A'..'Z' minus 65)
_rotor_wirings:
	// I: EKMFLGDQVZNTOWYHXUSPAIBRCJ
	byte 4, 10, 12, 5, 11, 6, 3, 16, 21, 25, 13, 19, 14, 22, 24, 7, 23, 20, 18, 15, 0, 8, 1, 17, 2, 9
	// II: AJDKSIRUXBLHWTMCQGZNPYFVOE
	byte 0, 9, 3, 10, 18, 8, 17, 20, 23, 1, 11, 7, 22, 19, 12, 2, 16, 6, 25, 13, 15, 24, 5, 21, 14, 4
	// III: BDFHJLCPRTXVZNYEIWGAKMUSQO
	byte 1, 3, 5, 7, 9, 11, 2, 15, 17, 19, 23, 21, 25, 13, 24, 4, 8, 22, 6, 0, 10, 12, 20, 18, 16, 14
	// IV: ESOVPZJAYQUIRHXLNFTGKDCMWB
	byte 4, 18, 14, 21, 15, 25, 9, 0, 24, 16, 20, 8, 17, 7, 23, 11, 13, 5, 19, 6, 10, 3, 2, 12, 22, 1
	// V: VZBRGITYUPSDNHLXAWMJQOFECK
	byte 21, 25, 1, 17, 6, 8, 19, 24, 20, 15, 18, 3, 13, 7, 11, 23, 0, 22, 12, 9, 16, 14, 5, 4, 2, 10
	// VI: JPGVOUMFYQBENHZRDKASXLICTW
	byte 9, 15, 6, 21, 14, 20, 12, 5, 24, 16, 1, 4, 13, 7, 25, 17, 3, 10, 0, 18, 23, 11, 8, 2, 19, 22
	// VII: NZJHGRCXMYSWBOUFAIVLPEKQDT
	byte 13, 25, 9, 7, 6, 17, 2, 23, 12, 24, 18, 22, 1, 14, 20, 5, 0, 8, 21, 11, 15, 4, 10, 16, 3, 19
	// VIII: FKQHTLXOCBJSPDZRAMEWNIUYGV
	byte 5, 10, 16, 7, 19, 11, 23, 14, 2, 1, 9, 18, 15, 3, 25, 17, 0, 12, 4, 22, 13, 8, 20, 24, 6, 21
	// Beta: LEYJVCNIXWPBQMDRTAKZGFUHOS
	byte 11, 4, 24, 9, 21, 2, 13, 8, 23, 22, 15, 1, 16, 12, 3, 17, 19, 0, 10, 25, 6, 5, 20, 7, 14, 18
	// Gamma: FSOKANUERHMBTIYCWLQPZXVGJD
	byte 5, 18, 14, 10, 0, 13, 20, 4, 17, 7, 12, 1, 19, 8, 24, 2, 22, 11, 16, 15, 25, 23, 21, 6, 9, 3

	// Primary and secondary turnover notches (I=Q(16), II=E(4), III=V(21), IV=J(9), V=Z(25), VI-VIII=Z(25)+M(12), Beta/Gamma=none(255))
_rotor_notch1:
	byte 16, 4, 21, 9, 25, 25, 25, 25, 255, 255

_rotor_notch2:
	byte 255, 255, 255, 255, 255, 12, 12, 12, 255, 255

	// 5 reflectors x 26 bytes = 130 bytes
_ukw_wirings:
	// UKW-A: EJMZALYXVBWFCRQUONTSPIKHGD
	byte 4, 9, 12, 25, 0, 11, 24, 23, 21, 1, 22, 5, 2, 17, 16, 20, 14, 13, 19, 18, 15, 8, 10, 7, 6, 3
	// UKW-B: YRUHQSLDPXNGOKMIEBFZCWVJAT
	byte 24, 17, 20, 7, 16, 18, 11, 3, 15, 23, 13, 6, 14, 10, 12, 8, 4, 1, 5, 25, 2, 22, 21, 9, 0, 19
	// UKW-C: FVPJIAOYEDRZXWGCTKUQSBNMHL
	byte 5, 21, 15, 9, 8, 0, 14, 24, 4, 3, 17, 25, 23, 22, 6, 2, 19, 10, 20, 16, 18, 1, 13, 12, 7, 11
	// UKW-B-Thin (M4): ENKQAUYWJICOPBLMDXZVFTHRGS
	byte 4, 13, 10, 16, 0, 20, 24, 22, 9, 8, 2, 14, 15, 1, 11, 12, 3, 23, 25, 21, 5, 19, 7, 17, 6, 18
	// UKW-C-Thin (M4): RDOBJNTKVEHMLFCWZAXGYIPSUQ
	byte 17, 3, 14, 1, 9, 13, 19, 10, 21, 4, 7, 12, 11, 5, 2, 22, 25, 0, 23, 6, 24, 8, 15, 18, 20, 16
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

align 16
init:
	do
		let st_in @ abi.arg0, cfg_in @ abi.arg1, rv @ abi.ret0
		let st @ abi.s0, cfg @ abi.s1, slot @ abi.s2, nslots @ abi.s3, tbl @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = st_in
			cfg = cfg_in
			if st == 0 then
				rv = 0
			else
				if cfg == 0 then
					rv = 0
				else
					t0 = mem8[cfg + EnigmaConfig.is_m4]
					if t0 >u 1 then
						rv = 0
					else
						mem8[st + EnigmaState.is_m4] = t0
						if t0 == 0 then
							nslots = 3
						else
							nslots = 4
						end

						// Validate reflector (0..4)
						t1 = mem8[cfg + EnigmaConfig.reflector]
						if t1 >=u 5 then
							rv = 0
						else
							// Copy reflector wiring: offset = t1 * 26
							a2 = t1
							a3 = 26
							a2 *= a3
							addr.near @tbl, _ukw_wirings
							tbl += a2
							a3 = 0
							while a3 <u 26 do
								t0 = mem8[tbl + a3]
								a2 = st
								a2 += EnigmaState.ukw
								mem8[a2 + a3] = t0
								a3 += 1
							end

							// Validate and load rotors
							rv = 1
							slot = 0
							while slot <u nslots do
								t0 = mem8[cfg + slot]	// rotors[slot]
								if t0 >=u 10 then
									rv = 0
									break
								end
								// For M4 slot 0, must be Beta (8) or Gamma (9); for stepping slots, must be I..VIII (0..7)
								t1 = mem8[st + EnigmaState.is_m4]
								if t1 == 1 then
									if slot == 0 then
										if t0 <u 8 then
											rv = 0
											break
										end
									else
										if t0 >=u 8 then
											rv = 0
											break
										end
									end
								else
									if t0 >=u 8 then
										rv = 0
										break
									end
								end

								// Validate ring & pos (< 26)
								a2 = cfg
								a2 += EnigmaConfig.rings
								t1 = mem8[a2 + slot]
								if t1 >=u 26 then
									rv = 0
									break
								end
								a3 = st
								a3 += EnigmaState.rings
								mem8[a3 + slot] = t1

								a2 = cfg
								a2 += EnigmaConfig.pos
								t1 = mem8[a2 + slot]
								if t1 >=u 26 then
									rv = 0
									break
								end
								a3 = st
								a3 += EnigmaState.pos
								mem8[a3 + slot] = t1

								// Load notches
								addr.near @tbl, _rotor_notch1
								t1 = mem8[tbl + t0]
								a3 = st
								a3 += EnigmaState.notch1
								mem8[a3 + slot] = t1

								addr.near @tbl, _rotor_notch2
								t1 = mem8[tbl + t0]
								a3 = st
								a3 += EnigmaState.notch2
								mem8[a3 + slot] = t1

								// Copy forward wiring & build inverse wiring
								a2 = t0
								a3 = 26
								a2 *= a3
								addr.near @tbl, _rotor_wirings
								tbl += a2

								a2 = slot
								a3 = 26
								a2 *= a3
								a3 = 0
								while a3 <u 26 do
									t0 = mem8[tbl + a3]
									t1 = st
									t1 += a2
									mem8[t1 + a3] = t0	// fwd[slot*26 + a3] = t0
									t1 += EnigmaState.inv
									mem8[t1 + t0] = a3	// inv[slot*26 + t0] = a3
									a3 += 1
								end

								slot += 1
							end

							// Validate and copy plugboard (all-zero = identity)
							if rv ~= 0 then
								a2 = cfg
								a2 += EnigmaConfig.plugboard
								t0 = 0
								a3 = 0
								while a3 <u 26 do
									t1 = mem8[a2 + a3]
									t0 |= t1
									a3 += 1
								end
								a3 = st
								a3 += EnigmaState.plug
								if t0 == 0 then
									t1 = 0
									while t1 <u 26 do
										mem8[a3 + t1] = t1
										t1 += 1
									end
								else
									t1 = 0
									while t1 <u 26 do
										t0 = mem8[a2 + t1]
										if t0 >=u 26 then
											rv = 0
											break
										end
										tbl = mem8[a2 + t0]
										if tbl ~= t1 then
											rv = 0
											break
										end
										mem8[a3 + t1] = t0
										t1 += 1
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

align 16
step_and_crypt_char:
	do
		let st_in @ abi.arg0, chr_in @ abi.arg1, rv @ abi.ret0
		let st @ abi.s0, base @ abi.s1, sig @ abi.s2, slot @ abi.s3, nslots @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st = st_in
			sig = chr_in
			sig &= 0xff

			base = 0
			if sig >=u 65 then
				if sig <=u 90 then
					base = 65
				else
					if sig >=u 97 then
						if sig <=u 122 then
							base = 97
						end
					end
				end
			end

			if base == 0 then
				rv = sig
			else
				sig -= base

				// Determine 3 stepping slots: (left, mid, right)
				// M3 (is_m4=0): (0, 1, 2), nslots=3
				// M4 (is_m4=1): (1, 2, 3), nslots=4
				t0 = mem8[st + EnigmaState.is_m4]
				if t0 == 0 then
					nslots = 3
					slot = 0	// left
				else
					nslots = 4
					slot = 1	// left
				end

				// Check mid_at_notch (slot+1) and right_at_notch (slot+2)
				a2 = st
				a2 += EnigmaState.pos
				a2 += slot
				t0 = mem8[a2 + 1]	// pos[mid]
				a3 = st
				a3 += EnigmaState.notch1
				a3 += slot
				t1 = mem8[a3 + 1]
				if t0 == t1 then
					a2 = 1
				else
					a3 = st
					a3 += EnigmaState.notch2
					a3 += slot
					t1 = mem8[a3 + 1]
					if t0 == t1 then
						a2 = 1
					else
						a2 = 0
					end
				end

				// right_at_notch -> a3
				t1 = st
				t1 += EnigmaState.pos
				t1 += slot
				t0 = mem8[t1 + 2]	// pos[right]
				t1 = st
				t1 += EnigmaState.notch1
				t1 += slot
				t1 = mem8[t1 + 2]
				if t0 == t1 then
					a3 = 1
				else
					t1 = st
					t1 += EnigmaState.notch2
					t1 += slot
					t1 = mem8[t1 + 2]
					if t0 == t1 then
						a3 = 1
					else
						a3 = 0
					end
				end

				// Authentic double-stepping anomaly
				t1 = st
				t1 += EnigmaState.pos
				t1 += slot
				if a2 ~= 0 then
					// Step left
					t0 = mem8[t1 + 0]
					t0 += 1
					if t0 == 26 then
						t0 = 0
					end
					mem8[t1 + 0] = t0
					// Step mid (double-step!)
					t0 = mem8[t1 + 1]
					t0 += 1
					if t0 == 26 then
						t0 = 0
					end
					mem8[t1 + 1] = t0
				else
					if a3 ~= 0 then
						// Step mid
						t0 = mem8[t1 + 1]
						t0 += 1
						if t0 == 26 then
							t0 = 0
						end
						mem8[t1 + 1] = t0
					end
				end
				// Always step right
				t0 = mem8[t1 + 2]
				t0 += 1
				if t0 == 26 then
					t0 = 0
				end
				mem8[t1 + 2] = t0

				// 1. Plugboard entry
				t1 = st
				t1 += EnigmaState.plug
				sig = mem8[t1 + sig]

				// 2. Forward pass through rotors: slot = nslots - 1 down to 0
				slot = nslots
				repeat
					slot -= 1
					a2 = st
					a2 += EnigmaState.pos
					t0 = mem8[a2 + slot]
					a2 = st
					a2 += EnigmaState.rings
					t1 = mem8[a2 + slot]
					// shift = (pos - ring + 26) % 26
					t0 += 26
					t0 -= t1
					if t0 >=u 26 then
						t0 -= 26
					end
					// sig = (sig + shift) % 26
					sig += t0
					if sig >=u 26 then
						sig -= 26
					end
					// sig = fwd[slot*26 + sig]
					a2 = slot
					a3 = 26
					a2 *= a3
					a2 += st
					sig = mem8[a2 + sig]
					// sig = (sig + 26 - shift) % 26
					sig += 26
					sig -= t0
					if sig >=u 26 then
						sig -= 26
					end
				until slot == 0

				// 3. Reflector
				t1 = st
				t1 += EnigmaState.ukw
				sig = mem8[t1 + sig]

				// 4. Inverse pass through rotors: slot = 0 up to nslots - 1
				slot = 0
				while slot <u nslots do
					a2 = st
					a2 += EnigmaState.pos
					t0 = mem8[a2 + slot]
					a2 = st
					a2 += EnigmaState.rings
					t1 = mem8[a2 + slot]
					t0 += 26
					t0 -= t1
					if t0 >=u 26 then
						t0 -= 26
					end
					sig += t0
					if sig >=u 26 then
						sig -= 26
					end
					a2 = slot
					a3 = 26
					a2 *= a3
					a2 += st
					a2 += EnigmaState.inv
					sig = mem8[a2 + sig]
					sig += 26
					sig -= t0
					if sig >=u 26 then
						sig -= 26
					end
					slot += 1
				end

				// 5. Plugboard exit
				t1 = st
				t1 += EnigmaState.plug
				sig = mem8[t1 + sig]

				sig += base
				rv = sig
			end
		end
		ret
	end

align 16
process:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let st @ abi.s0, src @ abi.s1, len @ abi.s2, dst @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st = a0
			src = a1
			len = a2
			dst = a3
			while len ~= 0 do
				a0 = st
				a1 = mem8[src]
				invoke step_and_crypt_char
				mem8[dst] = rv
				src += 1
				dst += 1
				len -= 1
			end
		end
		ret
	end
end
