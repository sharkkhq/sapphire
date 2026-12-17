// std/hash/fuzzy.asm — Layer 1: Locality-Sensitive & Fuzzy Hashes (SimHash, MinHash, CTPH/ssdeep)
// Dependencies: none (freestanding, zero OS/syscalls, zero global mutable state, 0-byte import, pin-safe).
// Regions: rodata, text

module_version 1, 0, 0

SIMHASH_BITS = 64
CTPH_MAX_LEN = 64
CTPH_MIN_BS = 3
CTPH_FNV_PRIME = 0x01000193
CTPH_FNV_INIT = 0x28021967

SM64_GAMMA = 0x9E3779B97F4A7C15
SM64_MUL1 = 0xBF58476D1CE4E5B9
SM64_MUL2 = 0x94D049BB133111EB

SWAR_M1 = 0x5555555555555555
SWAR_M2 = 0x3333333333333333
SWAR_M4 = 0x0F0F0F0F0F0F0F0F
SWAR_H01 = 0x0101010101010101

// ============================================================================
// Public Contracts & Hydro FFI Signatures
// ============================================================================

// hydro: function simhash64(tokens: *const u64, count: usize): u64
contract simhash64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function hamming64(a: u64, b: u64): u32
contract hamming64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function minhash_init(sig: *u64, k: usize)
contract minhash_init
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function minhash_update(sig: *u64, k: usize, item_hash: u64)
contract minhash_update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function minhash_similarity(a: *const u64, b: *const u64, k: usize): u32
contract minhash_similarity
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function ctph_hash(src: *const u8, len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract ctph_hash
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function ctph_compare(sig_a: *const u8, len_a: usize, sig_b: *const u8, len_b: usize): u32
contract ctph_compare
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

// _ctph_parse(sig, len, out_meta: u64[5]) -> ret0=1 if valid else 0
// out_meta = {bs, p1_ptr, p1_len, p2_ptr, p2_len}
contract _ctph_parse
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// _ctph_score(s1, n1, s2, n2) -> ret0=0..100
contract _ctph_score
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// ============================================================================
// Read-Only Data: Base64 Alphabet for CTPH
// ============================================================================

region rodata, align=16
_b64_table:
	byte 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x4f, 0x50
	byte 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66
	byte 0x67, 0x68, 0x69, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75, 0x76
	byte 0x77, 0x78, 0x79, 0x7a, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x2b, 0x2f
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ----------------------------------------------------------------------------
// SimHash64 & Hamming64
// ----------------------------------------------------------------------------

// simhash64(arg0=tokens, arg1=count) -> ret0=u64
simhash64:
	do
		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(weights: u64[64]), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1
			let toks @ abi.s0, cnt @ abi.s1, w_p @ abi.s2, idx @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1
			let res @ abi.ret0

			toks = a0
			cnt = a1
			addr_stack @w_p, frame.weights

			// Zero 64 signed accumulators
			idx = 0
			t0 = 0
			while idx <u 64 do
				mem64[w_p + idx * 8] = t0
				idx += 1
			end

			// Accumulate bit votes across all tokens
			while cnt >u 0 do
				t0 = mem64[toks]
				idx = 0
				while idx <u 64 do
					t1 = mem64[w_p + idx * 8]
					res = t0
					res &= 1
					if res ~= 0 then
						t1 += 1
					else
						t1 -= 1
					end
					mem64[w_p + idx * 8] = t1
					t0 >>= 1
					idx += 1
				end
				toks += 8
				cnt -= 1
			end

			// Build 64-bit fingerprint from bit 63 down to bit 0
			res = 0
			idx = 64
			while idx >u 0 do
				idx -= 1
				res <<= 1
				t0 = mem64[w_p + idx * 8]
				if t0 >s 0 then
					res |= 1
				end
			end
		end
		ret
	end

// hamming64(arg0=a, arg1=b) -> ret0=u32
hamming64:
	do
		let a_in @ abi.arg0, b_in @ abi.arg1
		let t0 @ abi.t0, mask @ abi.t1
		let xv @ abi.ret0

		xv := a_in
		xv ~= b_in

		// SWAR 64-bit popcount (GP-only, --no-simd safe)
		t0 = xv
		t0 >>= 1
		movi @mask, SWAR_M1
		t0 &= mask
		xv -= t0

		movi @mask, SWAR_M2
		t0 = xv
		t0 >>= 2
		t0 &= mask
		xv &= mask
		xv += t0

		t0 = xv
		t0 >>= 4
		xv += t0
		movi @mask, SWAR_M4
		xv &= mask

		movi @mask, SWAR_H01
		xv *= mask
		xv >>= 56
		ret
	end

// ----------------------------------------------------------------------------
// MinHash (Arbitrary k, Zero Cap)
// ----------------------------------------------------------------------------

// minhash_init(arg0=sig, arg1=k)
minhash_init:
	do
		let sig @ abi.arg0, cnt @ abi.arg1
		let maxv @ abi.t0

		maxv = 0
		maxv = ~maxv
		while cnt >u 0 do
			mem64[sig] = maxv
			sig += 8
			cnt -= 1
		end
		ret
	end

// minhash_update(arg0=sig, arg1=k, arg2=item_hash)
minhash_update:
	do
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let sig @ abi.s0, cnt @ abi.s1, item @ abi.s2, salt @ abi.s3
			let zv @ abi.t0, t1 @ abi.t1, mulc @ abi.arg3

			sig = a0
			cnt = a1
			item = a2
			salt = 0
			while cnt >u 0 do
				movi @mulc, SM64_GAMMA
				salt += mulc
				zv = item
				zv ~= salt
				t1 = zv
				t1 >>= 30
				zv ~= t1
				movi @mulc, SM64_MUL1
				zv *= mulc
				t1 = zv
				t1 >>= 27
				zv ~= t1
				movi @mulc, SM64_MUL2
				zv *= mulc
				t1 = zv
				t1 >>= 31
				zv ~= t1

				t1 = mem64[sig]
				if zv <u t1 then
					mem64[sig] = zv
				end
				sig += 8
				cnt -= 1
			end
		end
		ret
	end

// minhash_similarity(arg0=a, arg1=b, arg2=k) -> ret0=0..10000 (basis points)
minhash_similarity:
	do
		frame save abi.s0, align 16
			let pa @ abi.arg0, pb @ abi.arg1, cnt @ abi.arg2, idx @ abi.arg3
			let mcnt @ abi.s0
			let t0 @ abi.t0, t1 @ abi.t1
			let res @ abi.ret0

			if cnt == 0 then
				res = 0
			else
				t0 = pa
				mcnt = 0
				idx = 0
				while idx <u cnt do
					t1 = mem64[t0 + idx * 8]
					pa = mem64[pb + idx * 8]
					if t1 == pa then
						mcnt += 1
					end
					idx += 1
				end
				// (mcnt * 10000) / cnt
				t0 = 10000
				mcnt *= t0
				if_arch aarch64
					udiv @res, @mcnt, @cnt
				elseif_arch x86
					// Note: cnt is arg2 (rdx on sysv_x64)! Save cnt in t1 before xor rdx, rdx!
					mov @t1, @cnt
					mov rax, @mcnt
					xor rdx, rdx
					div @t1
				end
			end
		end
		ret
	end

// ----------------------------------------------------------------------------
// CTPH / ssdeep-style Context-Triggered Piecewise Hash
// ----------------------------------------------------------------------------

// ctph_hash(arg0=src, arg1=len, arg2=dst, arg3=dst_cap) -> (ret0=written, ret1=ok_bool)
ctph_hash:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p1_buf: u8[64], p2_buf: u8[64], win: u8[8], bs_s: u64, dst_s: u64, cap_s: u64, p1_len: u64, p2_len: u64, rx: u64, ry: u64, rz: u64, rc: u64, fh1: u64, fh2: u64, dec_buf: u8[24]), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, len @ abi.s1, bs @ abi.s2, pos @ abi.s3, b64 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0, rv1 @ abi.ret1

			src = a0
			len = a1
			mem64[stack + frame.dst_s] = a2
			mem64[stack + frame.cap_s] = a3
			addr.near @b64, _b64_table

			// Initial blocksize: bs = 3; while bs * 64 < len (guarding u64 wrap): bs <<= 1
			bs = CTPH_MIN_BS
			t0 = bs
			t0 <<= 6
			while t0 <u len do
				t1 = t0
				t1 >>= 63
				if t1 ~= 0 then
					break
				end
				bs <<= 1
				t0 = bs
				t0 <<= 6
			end

			// Adaptive pass loop (at most halves bs until p1_len >= 32 or bs <= 3)
			repeat
				t0 = 0
				mem64[stack + frame.win] = t0
				mem64[stack + frame.rx] = t0
				mem64[stack + frame.ry] = t0
				mem64[stack + frame.rz] = t0
				mem64[stack + frame.rc] = t0
				mem64[stack + frame.p1_len] = t0
				mem64[stack + frame.p2_len] = t0
				movi @t0, CTPH_FNV_INIT
				mem64[stack + frame.fh1] = t0
				mem64[stack + frame.fh2] = t0

				pos = 0
				while pos <u len do
					// bval in a0
					a0 = mem8[src + pos]

					// Update FNV hashes h1, h2
					movi @a1, CTPH_FNV_PRIME
					t0 = mem64[stack + frame.fh1]
					t0:32 *= a1:32
					t0:32 ~= a0:32
					mem64[stack + frame.fh1] = t0

					t0 = mem64[stack + frame.fh2]
					t0:32 *= a1:32
					t0:32 ~= a0:32
					mem64[stack + frame.fh2] = t0

					// Update 7-byte rolling hash:
					// y -= x; y += 7 * bval; x += bval; x -= win[c]; win[c] = bval; c = (c + 1) % 7; z = (z << 5) ^ bval
					t0 = mem64[stack + frame.rx]
					t1 = mem64[stack + frame.ry]
					t1:32 -= t0:32
					a1 = a0
					a2 = 7
					a1:32 *= a2:32
					t1:32 += a1:32
					mem64[stack + frame.ry] = t1

					t0:32 += a0:32
					a2 = mem64[stack + frame.rc]
					addr_stack @a3, frame.win
					a1 = mem8[a3 + a2]
					t0:32 -= a1:32
					mem64[stack + frame.rx] = t0
					mem8[a3 + a2] = a0
					a2 += 1
					if a2 >=u 7 then
						a2 = 0
					end
					mem64[stack + frame.rc] = a2

					a1 = mem64[stack + frame.rz]
					a1:32 <<= 5
					a1:32 ~= a0:32
					mem64[stack + frame.rz] = a1

					// roll = (x + y + z) as u32
					a0:32 = t0:32
					a0:32 += t1:32
					a0:32 += a1:32

					// Check trigger for bs: (roll % bs) == (bs - 1)
					if_arch aarch64
						udiv @t0, @a0, @bs
						msub @t0, @t0, @bs, @a0
					elseif_arch x86
						mov rax, @a0
						xor rdx, rdx
						div @bs
						mov @t0, rdx
					end
					t1 = bs
					t1 -= 1
					if t0 == t1 then
						t0 = mem64[stack + frame.fh1]
						t0 &= 63
						t1 = mem8[b64 + t0]
						a1 = mem64[stack + frame.p1_len]
						addr_stack @a2, frame.p1_buf
						if a1 <u 63 then
							mem8[a2 + a1] = t1
							a1 += 1
							mem64[stack + frame.p1_len] = a1
						else
							mem8[a2 + 63] = t1
						end
						movi @t0, CTPH_FNV_INIT
						mem64[stack + frame.fh1] = t0
					end

					// Check trigger for 2*bs: (roll % (2*bs)) == (2*bs - 1)
					a3 = bs
					a3 <<= 1
					if_arch aarch64
						udiv @t0, @a0, @a3
						msub @t0, @t0, @a3, @a0
					elseif_arch x86
						mov rax, @a0
						xor rdx, rdx
						div @a3
						mov @t0, rdx
					end
					t1 = a3
					t1 -= 1
					if t0 == t1 then
						t0 = mem64[stack + frame.fh2]
						t0 &= 63
						t1 = mem8[b64 + t0]
						a1 = mem64[stack + frame.p2_len]
						addr_stack @a2, frame.p2_buf
						if a1 <u 31 then
							mem8[a2 + a1] = t1
							a1 += 1
							mem64[stack + frame.p2_len] = a1
						else
							mem8[a2 + 31] = t1
						end
						movi @t0, CTPH_FNV_INIT
						mem64[stack + frame.fh2] = t0
					end

					pos += 1
				end

				// Finalize trailing chars if len > 0
				if len >u 0 then
					t0 = mem64[stack + frame.fh1]
					t0 &= 63
					t1 = mem8[b64 + t0]
					a1 = mem64[stack + frame.p1_len]
					addr_stack @a2, frame.p1_buf
					if a1 <u 64 then
						mem8[a2 + a1] = t1
						a1 += 1
						mem64[stack + frame.p1_len] = a1
					else
						mem8[a2 + 63] = t1
					end

					t0 = mem64[stack + frame.fh2]
					t0 &= 63
					t1 = mem8[b64 + t0]
					a1 = mem64[stack + frame.p2_len]
					addr_stack @a2, frame.p2_buf
					if a1 <u 32 then
						mem8[a2 + a1] = t1
						a1 += 1
						mem64[stack + frame.p2_len] = a1
					else
						mem8[a2 + 31] = t1
					end
				end

				// Stop if bs <= CTPH_MIN_BS or p1_len >= 32
				t0 = mem64[stack + frame.p1_len]
				if bs <=u CTPH_MIN_BS then
					break
				end
				if t0 >=u 32 then
					break
				end
				bs >>= 1
			until bs <u CTPH_MIN_BS

			// Format decimal bs into dec_buf (reversed) — use b64 (abi.s4) to keep pointer safe across x86 div (rdx)
			addr_stack @b64, frame.dec_buf
			pos = 0
			a0 = bs
			a3 = 10
			repeat
				if_arch aarch64
					udiv @t0, @a0, @a3
					msub @t1, @t0, @a3, @a0
				elseif_arch x86
					mov rax, @a0
					xor rdx, rdx
					div @a3
					mov @t0, rax
					mov @t1, rdx
				end
				t1 += 0x30
				mem8[b64 + pos] = t1
				pos += 1
				a0 = t0
			until a0 == 0

			// Compute total output length: pos + 1 + p1_len + 1 + p2_len
			t0 = pos
			t0 += 2
			t1 = mem64[stack + frame.p1_len]
			t0 += t1
			t1 = mem64[stack + frame.p2_len]
			t0 += t1
			a3 = mem64[stack + frame.cap_s]
			if t0 >u a3 then
				rv0 = 0
				rv1 = 0
			else
				// Copy decimal bs reversed into dst
				a1 = mem64[stack + frame.dst_s]
				a0 = 0
				while pos >u 0 do
					pos -= 1
					t1 = mem8[b64 + pos]
					mem8[a1 + a0] = t1
					a0 += 1
				end
				t1 = 0x3A
				mem8[a1 + a0] = t1
				a0 += 1

				// Copy p1_buf
				addr_stack @a2, frame.p1_buf
				pos = 0
				t0 = mem64[stack + frame.p1_len]
				while pos <u t0 do
					t1 = mem8[a2 + pos]
					mem8[a1 + a0] = t1
					a0 += 1
					pos += 1
				end
				t1 = 0x3A
				mem8[a1 + a0] = t1
				a0 += 1

				// Copy p2_buf
				addr_stack @a2, frame.p2_buf
				pos = 0
				t0 = mem64[stack + frame.p2_len]
				while pos <u t0 do
					t1 = mem8[a2 + pos]
					mem8[a1 + a0] = t1
					a0 += 1
					pos += 1
				end

				rv0 := a0
				rv1 = 1
			end
		end
		ret
	end

// _ctph_parse(arg0=sig, arg1=len, arg2=out_meta[5]) -> ret0=1 if valid else 0
_ctph_parse:
	do
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let sig @ abi.s0, len @ abi.s1, meta @ abi.s2, pos @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			sig = a0
			len = a1
			meta = a2
			pos = 0

			// Parse decimal blocksize before first ':'
			a3 = 0
			a1 = 0
			while pos <u len do
				t0 = mem8[sig + pos]
				if t0 == 0x3A then
					break
				end
				if t0 <u 0x30 then
					pos = len
					break
				end
				if t0 >u 0x39 then
					pos = len
					break
				end
				t0 -= 0x30
				t1 = 10
				a3 *= t1
				a3 += t0
				a1 = 1
				pos += 1
			end

			rv = 0
			if a1 ~= 0 then
				if pos <u len then
					if a3 >u 0 then
						mem64[meta] = a3
						pos += 1
						// p1_ptr = sig + pos
						t0 = sig
						t0 += pos
						mem64[meta + 8] = t0
						a1 = pos
						while pos <u len do
							t0 = mem8[sig + pos]
							if t0 == 0x3A then
								break
							end
							pos += 1
						end
						if pos <u len then
							t0 = pos
							t0 -= a1
							if t0 <=u CTPH_MAX_LEN then
								mem64[meta + 16] = t0
								pos += 1
								t0 = sig
								t0 += pos
								mem64[meta + 24] = t0
								t1 = len
								t1 -= pos
								if t1 <=u CTPH_MAX_LEN then
									mem64[meta + 32] = t1
									rv = 1
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// _ctph_score(arg0=s1, arg1=n1, arg2=s2, arg3=n2) -> ret0=0..100
_ctph_score:
	do
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(row_a: u32[65], row_b: u32[65], s1_s: u64, n1_s: u64, s2_s: u64, n2_s: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let prev_p @ abi.s0, cur_p @ abi.s1, i_idx @ abi.s2, j_idx @ abi.s3, n2_r @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			mem64[stack + frame.s1_s] = a0
			mem64[stack + frame.n1_s] = a1
			mem64[stack + frame.s2_s] = a2
			mem64[stack + frame.n2_s] = a3

			if a1 == 0 then
				if a3 == 0 then
					rv = 100
				else
					rv = 0
				end
			elseif a3 == 0 then
				rv = 0
			else
				n2_r = a3
				addr_stack @prev_p, frame.row_a
				addr_stack @cur_p, frame.row_b

				// Initialize prev[j] = j for j = 0..n2
				j_idx = 0
				while j_idx <=u n2_r do
					mem32[prev_p + j_idx * 4] = j_idx:32
					j_idx += 1
				end

				// DP rows for i = 1..n1
				i_idx = 1
				a1 = mem64[stack + frame.n1_s]
				while i_idx <=u a1 do
					mem32[cur_p] = i_idx:32
					a0 = mem64[stack + frame.s1_s]
					t0 = i_idx
					t0 -= 1
					// ch_a in a0
					a0 = mem8[a0 + t0]
					a2 = mem64[stack + frame.s2_s]

					j_idx = 1
					while j_idx <=u n2_r do
						// cost = (ch_a == s2[j-1]) ? 0 : 1
						t0 = j_idx
						t0 -= 1
						t1 = mem8[a2 + t0]
						if a0 == t1 then
							a3 = 0
						else
							a3 = 1
						end
						// sub = prev[j-1] + cost
						t0 = mem32[prev_p + t0 * 4]
						t0 += a3
						// del = prev[j] + 1
						t1 = mem32[prev_p + j_idx * 4]
						t1 += 1
						if t1 <u t0 then
							t0 = t1
						end
						// ins = cur[j-1] + 1
						t1 = j_idx
						t1 -= 1
						t1 = mem32[cur_p + t1 * 4]
						t1 += 1
						if t1 <u t0 then
							t0 = t1
						end
						mem32[cur_p + j_idx * 4] = t0:32
						j_idx += 1
					end

					// Swap prev_p and cur_p
					t0 = prev_p
					prev_p = cur_p
					cur_p = t0
					i_idx += 1
					a1 = mem64[stack + frame.n1_s]
				end

				// edit_dist = prev_p[n2]
				t0 = mem32[prev_p + n2_r * 4]
				t1 = mem64[stack + frame.n1_s]
				if n2_r >u t1 then
					t1 = n2_r
				end
				if t0 >=u t1 then
					rv = 0
				else
					// score = ((max_len - edit_dist) * 100) / max_len
					a0 = t1
					a0 -= t0
					a1 = 100
					a0 *= a1
					if_arch aarch64
						udiv @rv, @a0, @t1
					elseif_arch x86
						mov rax, @a0
						xor rdx, rdx
						div @t1
					end
				end
			end
		end
		ret
	end

// ctph_compare(arg0=sig_a, arg1=len_a, arg2=sig_b, arg3=len_b) -> ret0=0..100
ctph_compare:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(meta_a: u64[5], meta_b: u64[5], sig_b_s: u64, len_b_s: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let bs_a @ abi.s0, bs_b @ abi.s1, best @ abi.s2
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			mem64[stack + frame.sig_b_s] = a2
			mem64[stack + frame.len_b_s] = a3

			addr_stack @a2, frame.meta_a
			invoke _ctph_parse
			if rv == 0 then
				rv = 0
			else
				a0 = mem64[stack + frame.sig_b_s]
				a1 = mem64[stack + frame.len_b_s]
				addr_stack @a2, frame.meta_b
				invoke _ctph_parse
				if rv == 0 then
					rv = 0
				else
					bs_a = mem64[stack + frame.meta_a]
					bs_b = mem64[stack + frame.meta_b]
					if bs_a == bs_b then
						a0 = mem64[stack + frame.meta_a + 8]
						a1 = mem64[stack + frame.meta_a + 16]
						a2 = mem64[stack + frame.meta_b + 8]
						a3 = mem64[stack + frame.meta_b + 16]
						invoke _ctph_score
						best = rv

						a0 = mem64[stack + frame.meta_a + 24]
						a1 = mem64[stack + frame.meta_a + 32]
						a2 = mem64[stack + frame.meta_b + 24]
						a3 = mem64[stack + frame.meta_b + 32]
						invoke _ctph_score
						if best >u rv then
							rv = best
						end
					else
						t0 = bs_b
						t0 <<= 1
						t1 = bs_a
						t1 <<= 1
						if bs_a == t0 then
							a0 = mem64[stack + frame.meta_a + 8]
							a1 = mem64[stack + frame.meta_a + 16]
							a2 = mem64[stack + frame.meta_b + 24]
							a3 = mem64[stack + frame.meta_b + 32]
							invoke _ctph_score
						elseif bs_b == t1 then
							a0 = mem64[stack + frame.meta_a + 24]
							a1 = mem64[stack + frame.meta_a + 32]
							a2 = mem64[stack + frame.meta_b + 8]
							a3 = mem64[stack + frame.meta_b + 16]
							invoke _ctph_score
						else
							rv = 0
						end
					end
				end
			end
		end
		ret
	end
end
