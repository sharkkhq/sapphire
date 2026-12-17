// std/compress/corphish/aquajet.asm — Layer 1: Corphish Tier 2 (AquaJet) Ultra-Fast Byte-Aligned LZ
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
// Wire format per docs/corphish-spec.md section 4.1:
//   - Token u8: lit_code = tok >> 5 (0..7), off_code = (tok >> 3) & 3 (0..2=rep0..2, 3=explicit),
//     ml_code = tok & 7 (0=final literal-only, 1..6 => ml=3..8, 7 => 9+extra).
//   - Supports quantum-local AND cross-quantum history (hist_base + hist_pos, persistent u32[3] rep_ptr).
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Constants
// ============================================================================

ENC_SCRATCH_SIZE = 16384
HASH_SIZE        = 4096
MAX_WINDOW       = 8388608
MIN_MATCH        = 3
HASH_MULT        = 0x9E3779B1

// ============================================================================
// Structs (layout=c)
// ============================================================================

struct AquaJetParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	hist_base: ptr
	hist_pos: usize
	rep_ptr: ptr
end

assert AquaJetParams.src == 0
assert AquaJetParams.src_len == 8
assert AquaJetParams.dst == 16
assert AquaJetParams.dst_cap == 24
assert AquaJetParams.scratch == 32
assert AquaJetParams.scratch_len == 40
assert AquaJetParams.hist_base == 48
assert AquaJetParams.hist_pos == 56
assert AquaJetParams.rep_ptr == 64
assert AquaJetParams.SIZE == 72
assert AquaJetParams.ALIGN == 8

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function enc_scratch_size(): usize
contract enc_scratch_size
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode_quantum(p: *const AquaJetParams): (usize, bool)
contract encode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function decode_quantum(p: *const AquaJetParams): (usize, bool)
contract decode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Returns required encoder scratch size in bytes (16 KiB = u32[4096] hash table).
enc_scratch_size:
	do
		let res @ abi.ret0
		res = ENC_SCRATCH_SIZE
		ret
	end

// Compress one quantum using AquaJet (Tier 2). Returns (comp_len, true) or (0, false).
encode_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, ip @ abi.s2, anchor @ abi.s3, op @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dst: u64, dcap: u64, ht: u64, hbase: u64, hpos: u64, rptr: u64, rep0: u64, rep1: u64, rep2: u64, off_code: u64, moff: u64, mlen: u64), align 16
			slen = mem64[a0 + AquaJetParams.src_len]
			if slen == 0 then
				r0 = 0
				r1 = 1
				goto .aj_enc_done
			end

			src = mem64[a0 + AquaJetParams.src]
			t0 = mem64[a0 + AquaJetParams.dst]
			t1 = mem64[a0 + AquaJetParams.dst_cap]
			if src == 0 then
				goto .aj_enc_fail
			end
			if t0 == 0 then
				goto .aj_enc_fail
			end
			mem64[stack + frame.dst] = t0
			mem64[stack + frame.dcap] = t1

			t0 = mem64[a0 + AquaJetParams.scratch]
			t1 = mem64[a0 + AquaJetParams.scratch_len]
			if t0 == 0 then
				goto .aj_enc_fail
			end
			a1 = ENC_SCRATCH_SIZE
			if t1 <u a1 then
				goto .aj_enc_fail
			end
			mem64[stack + frame.ht] = t0

			// Resolve history base and offset
			t0 = mem64[a0 + AquaJetParams.hist_base]
			t1 = mem64[a0 + AquaJetParams.hist_pos]
			if t0 == 0 then
				t0 := src
				t1 = 0
			else
				a1 := t0
				a1 += t1
				if a1 ~= src then
					goto .aj_enc_fail
				end
			end
			mem64[stack + frame.hbase] = t0
			mem64[stack + frame.hpos] = t1

			// Ensure abs_pos fits in u32 (< 0xFFFFFFFF sentinel)
			a1 := t1
			a1 += slen
			movi @a2, 0xFFFFFFFF
			if a1 >=u a2 then
				goto .aj_enc_fail
			end

			// Load or initialize repeat offsets
			t0 = mem64[a0 + AquaJetParams.rep_ptr]
			mem64[stack + frame.rptr] = t0
			if t0 ~= 0 then
				movi @a2, MAX_WINDOW
				t1 = mem32[t0]
				if t1 == 0 then
					goto .aj_enc_fail
				end
				if t1 >u a2 then
					goto .aj_enc_fail
				end
				mem64[stack + frame.rep0] = t1

				t1 = mem32[t0 + 4]
				if t1 == 0 then
					goto .aj_enc_fail
				end
				if t1 >u a2 then
					goto .aj_enc_fail
				end
				mem64[stack + frame.rep1] = t1

				t1 = mem32[t0 + 8]
				if t1 == 0 then
					goto .aj_enc_fail
				end
				if t1 >u a2 then
					goto .aj_enc_fail
				end
				mem64[stack + frame.rep2] = t1
			else
				t1 = 1
				mem64[stack + frame.rep0] = t1
				t1 = 4
				mem64[stack + frame.rep1] = t1
				t1 = 8
				mem64[stack + frame.rep2] = t1
			end

			// Clear 16 KiB hash table to 0xFFFFFFFF
			a0 = mem64[stack + frame.ht]
			a1 = 0
			a2 = ENC_SCRATCH_SIZE
			movi @t0, 0xFFFFFFFFFFFFFFFF
			while a1 <u a2 do
				mem64[a0 + a1] = t0
				a1 += 8
			end

			// Pre-seed recent cross-quantum history (up to 4096B, stride 2)
			a2 = mem64[stack + frame.hpos]
			if a2 >=u 4 then
				a1 = 0
				t0 = 4096
				if a2 >u t0 then
					a1 := a2
					a1 -= t0
				end
				a2 -= 3
				a3 = mem64[stack + frame.hbase]
				while a1 <u a2 do
					t0 = mem32[a3 + a1]
					movi @t1, HASH_MULT
					t0 *= t1
					t0 <<= 32
					t0 >>= 52
					t0 <<= 2
					mem32[a0 + t0] = a1
					a1 += 2
				end
			end

			ip = 0
			anchor = 0
			op = 0

			// Main LZ scan loop
			while ip <u slen do
				a0 := slen
				a0 -= ip
				if a0 <u MIN_MATCH then
					break
				end

				// abs_pos = hpos + ip
				a1 = mem64[stack + frame.hpos]
				a1 += ip
				a3 = mem64[stack + frame.hbase]

				// Step A: Priority check rep0, rep1, rep2 for >= 3-byte match
				a2 = mem64[stack + frame.rep0]
				if a2 <=u a1 then
					t0 := a1
					t0 -= a2
					t0 += a3
					t1 = mem8[src + ip]
					a0 = mem8[t0]
					if t1 == a0 then
						t1 := ip
						t1 += 1
						t1 = mem16[src + t1]
						a0 = mem16[t0 + 1]
						if t1 == a0 then
							a0 = 0
							mem64[stack + frame.off_code] = a0
							mem64[stack + frame.moff] = a2
							a1 = 3
							goto .aj_enc_extend
						end
					end
				end

				a2 = mem64[stack + frame.rep1]
				if a2 <=u a1 then
					t0 := a1
					t0 -= a2
					t0 += a3
					t1 = mem8[src + ip]
					a0 = mem8[t0]
					if t1 == a0 then
						t1 := ip
						t1 += 1
						t1 = mem16[src + t1]
						a0 = mem16[t0 + 1]
						if t1 == a0 then
							a0 = 1
							mem64[stack + frame.off_code] = a0
							mem64[stack + frame.moff] = a2
							a1 = 3
							goto .aj_enc_extend
						end
					end
				end

				a2 = mem64[stack + frame.rep2]
				if a2 <=u a1 then
					t0 := a1
					t0 -= a2
					t0 += a3
					t1 = mem8[src + ip]
					a0 = mem8[t0]
					if t1 == a0 then
						t1 := ip
						t1 += 1
						t1 = mem16[src + t1]
						a0 = mem16[t0 + 1]
						if t1 == a0 then
							a0 = 2
							mem64[stack + frame.off_code] = a0
							mem64[stack + frame.moff] = a2
							a1 = 3
							goto .aj_enc_extend
						end
					end
				end

				// Step B: 4-byte hash probe (when ip + 4 <= slen)
				a0 := slen
				a0 -= ip
				if a0 >=u 4 then
					a0 = mem32[src + ip]
					t0 := a0
					movi @t1, HASH_MULT
					t0 *= t1
					t0 <<= 32
					t0 >>= 52
					t0 <<= 2
					a2 = mem64[stack + frame.ht]
					t1 = mem32[a2 + t0]
					mem32[a2 + t0] = a1
					movi @a2, 0xFFFFFFFF
					if t1 ~= a2 then
						if t1 <u a1 then
							a2 := a1
							a2 -= t1
							movi @t0, MAX_WINDOW
							if a2 <=u t0 then
								t0 := a3
								t0 += t1
								t1 = mem32[t0]
								if t1 == a0 then
									a0 = 3
									mem64[stack + frame.off_code] = a0
									mem64[stack + frame.moff] = a2
									a1 = 4
									goto .aj_enc_extend
								end
							end
						end
					end
				end

				// No match at ip: advance with gentle acceleration on long literal runs
				t0 := ip
				t0 -= anchor
				t0 >>= 7
				ip += 1
				ip += t0
				continue

				.aj_enc_extend:
				// t0 = match source pointer, a1 = initial match length (3 or 4)
				// Extend match length up to slen - ip using 8-byte comparisons + byte tail
				a2 := slen
				a2 -= ip
				a3 := src
				a3 += ip
				while a1 <u a2 do
					t1 := a2
					t1 -= a1
					if t1 <u 8 then
						break
					end
					a0 = mem64[a3 + a1]
					t1 = mem64[t0 + a1]
					if a0 ~= t1 then
						break
					end
					a1 += 8
				end
				while a1 <u a2 do
					a0 = mem8[a3 + a1]
					t1 = mem8[t0 + a1]
					if a0 ~= t1 then
						break
					end
					a1 += 1
				end
				mem64[stack + frame.mlen] = a1

				// Emit token: lit_code (bits 7..5), off_code (bits 4..3), ml_code (bits 2..0)
				a0 := ip
				a0 -= anchor
				t0 := a0
				if t0 >u 7 then
					t0 = 7
				end
				t0 <<= 5
				t1 = mem64[stack + frame.off_code]
				t1 <<= 3
				t0 |= t1
				// a1 = match_len (>= 3)
				if a1 <u 9 then
					t1 := a1
					t1 -= 2
				else
					t1 = 7
				end
				t0 |= t1

				a2 = mem64[stack + frame.dst]
				a3 = mem64[stack + frame.dcap]
				if op >=u a3 then
					goto .aj_enc_fail
				end
				mem8[a2 + op] = t0
				op += 1

				// Emit lit_len extra bytes if lit_len >= 7
				if a0 >=u 7 then
					t0 := a0
					t0 -= 7
					while t0 >=u 255 do
						if op >=u a3 then
							goto .aj_enc_fail
						end
						t1 = 255
						mem8[a2 + op] = t1
						op += 1
						t0 -= 255
					end
					if op >=u a3 then
						goto .aj_enc_fail
					end
					mem8[a2 + op] = t0
					op += 1
				end

				// Copy lit_len literals from src + anchor to dst + op
				t0 := a3
				t0 -= op
				if a0 >u t0 then
					goto .aj_enc_fail
				end
				t0 = 0
				t1 := src
				t1 += anchor
				a1 := a2
				a1 += op
				while t0 <u a0 do
					a2 := a0
					a2 -= t0
					if a2 <u 8 then
						break
					end
					a3 = mem64[t1 + t0]
					mem64[a1 + t0] = a3
					t0 += 8
				end
				while t0 <u a0 do
					a3 = mem8[t1 + t0]
					mem8[a1 + t0] = a3
					t0 += 1
				end
				op += a0
				a2 = mem64[stack + frame.dst]
				a3 = mem64[stack + frame.dcap]

				// Emit explicit offset if off_code == 3
				t0 = mem64[stack + frame.off_code]
				if t0 == 3 then
					t1 = mem64[stack + frame.moff]
					a0 = 65535
					if t1 <=u a0 then
						a0 := a3
						a0 -= op
						if a0 <u 2 then
							goto .aj_enc_fail
						end
						mem16[a2 + op] = t1
						op += 2
					else
						a0 := a3
						a0 -= op
						if a0 <u 6 then
							goto .aj_enc_fail
						end
						a0 = 0
						mem16[a2 + op] = a0
						a0 := a2
						a0 += op
						mem32[a0 + 2] = t1
						op += 6
					end
				end

				// Emit match_len extra bytes if match_len >= 9
				a1 = mem64[stack + frame.mlen]
				if a1 >=u 9 then
					t0 := a1
					t0 -= 9
					while t0 >=u 255 do
						if op >=u a3 then
							goto .aj_enc_fail
						end
						t1 = 255
						mem8[a2 + op] = t1
						op += 1
						t0 -= 255
					end
					if op >=u a3 then
						goto .aj_enc_fail
					end
					mem8[a2 + op] = t0
					op += 1
				end

				// Rotate repeat offsets
				t0 = mem64[stack + frame.off_code]
				if t0 == 1 then
					a0 = mem64[stack + frame.rep0]
					a1 = mem64[stack + frame.rep1]
					mem64[stack + frame.rep0] = a1
					mem64[stack + frame.rep1] = a0
				elseif t0 == 2 then
					a0 = mem64[stack + frame.rep0]
					a1 = mem64[stack + frame.rep1]
					t1 = mem64[stack + frame.rep2]
					mem64[stack + frame.rep0] = t1
					mem64[stack + frame.rep1] = a0
					mem64[stack + frame.rep2] = a1
				elseif t0 == 3 then
					a0 = mem64[stack + frame.rep0]
					a1 = mem64[stack + frame.rep1]
					t1 = mem64[stack + frame.moff]
					mem64[stack + frame.rep0] = t1
					mem64[stack + frame.rep1] = a0
					mem64[stack + frame.rep2] = a1
				end

				// Advance ip and anchor
				a1 = mem64[stack + frame.mlen]
				ip += a1
				anchor := ip

				// Warm hash table at ip - 2
				if ip >=u 2 then
					a0 := ip
					a0 += 2
					if a0 <=u slen then
						a0 := ip
						a0 -= 2
						t0 = mem32[src + a0]
						movi @t1, HASH_MULT
						t0 *= t1
						t0 <<= 32
						t0 >>= 52
						t0 <<= 2
						a1 = mem64[stack + frame.hpos]
						a1 += a0
						a2 = mem64[stack + frame.ht]
						mem32[a2 + t0] = a1
					end
				end
			end

			// Emit final literal-only token (ml_code = 0, off_code = 0) if trailing literals remain
			a0 := slen
			a0 -= anchor
			if a0 >u 0 then
				a2 = mem64[stack + frame.dst]
				a3 = mem64[stack + frame.dcap]
				t0 := a0
				if t0 >u 7 then
					t0 = 7
				end
				t0 <<= 5
				if op >=u a3 then
					goto .aj_enc_fail
				end
				mem8[a2 + op] = t0
				op += 1

				if a0 >=u 7 then
					t0 := a0
					t0 -= 7
					while t0 >=u 255 do
						if op >=u a3 then
							goto .aj_enc_fail
						end
						t1 = 255
						mem8[a2 + op] = t1
						op += 1
						t0 -= 255
					end
					if op >=u a3 then
						goto .aj_enc_fail
					end
					mem8[a2 + op] = t0
					op += 1
				end

				t0 := a3
				t0 -= op
				if a0 >u t0 then
					goto .aj_enc_fail
				end
				t0 = 0
				t1 := src
				t1 += anchor
				a1 := a2
				a1 += op
				while t0 <u a0 do
					a2 := a0
					a2 -= t0
					if a2 <u 8 then
						break
					end
					a3 = mem64[t1 + t0]
					mem64[a1 + t0] = a3
					t0 += 8
				end
				while t0 <u a0 do
					a3 = mem8[t1 + t0]
					mem8[a1 + t0] = a3
					t0 += 1
				end
				op += a0
			end

			// Persist repeat offsets if caller supplied rep_ptr
			t0 = mem64[stack + frame.rptr]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.rep0]
				mem32[t0] = t1
				t1 = mem64[stack + frame.rep1]
				mem32[t0 + 4] = t1
				t1 = mem64[stack + frame.rep2]
				mem32[t0 + 8] = t1
			end

			r0 := op
			r1 = 1
			goto .aj_enc_done

			.aj_enc_fail:
			r0 = 0
			r1 = 0
			.aj_enc_done:
		end
		ret
	end

// Decompress one AquaJet (Tier 2) quantum. dst_cap must equal exact q_raw_len.
// Returns (q_raw_len, true) iff dst_pos == dst_cap && src_pos == src_len; else (0, false).
decode_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, spos @ abi.s2, dst @ abi.s3, dpos @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dcap: u64, hpos: u64, rptr: u64, rep0: u64, rep1: u64, rep2: u64, off_code: u64, ml_code: u64), align 16
			slen = mem64[a0 + AquaJetParams.src_len]
			t0 = mem64[a0 + AquaJetParams.dst_cap]
			if t0 == 0 then
				if slen == 0 then
					r0 = 0
					r1 = 1
					goto .aj_dec_done
				end
				goto .aj_dec_fail
			end
			if slen == 0 then
				goto .aj_dec_fail
			end

			src = mem64[a0 + AquaJetParams.src]
			dst = mem64[a0 + AquaJetParams.dst]
			if src == 0 then
				goto .aj_dec_fail
			end
			if dst == 0 then
				goto .aj_dec_fail
			end
			mem64[stack + frame.dcap] = t0

			// Resolve history base and offset
			t0 = mem64[a0 + AquaJetParams.hist_base]
			t1 = mem64[a0 + AquaJetParams.hist_pos]
			if t0 == 0 then
				t1 = 0
			else
				a1 := t0
				a1 += t1
				if a1 ~= dst then
					goto .aj_dec_fail
				end
			end
			mem64[stack + frame.hpos] = t1

			// Load or initialize repeat offsets
			t0 = mem64[a0 + AquaJetParams.rep_ptr]
			mem64[stack + frame.rptr] = t0
			if t0 ~= 0 then
				movi @a2, MAX_WINDOW
				t1 = mem32[t0]
				if t1 == 0 then
					goto .aj_dec_fail
				end
				if t1 >u a2 then
					goto .aj_dec_fail
				end
				mem64[stack + frame.rep0] = t1

				t1 = mem32[t0 + 4]
				if t1 == 0 then
					goto .aj_dec_fail
				end
				if t1 >u a2 then
					goto .aj_dec_fail
				end
				mem64[stack + frame.rep1] = t1

				t1 = mem32[t0 + 8]
				if t1 == 0 then
					goto .aj_dec_fail
				end
				if t1 >u a2 then
					goto .aj_dec_fail
				end
				mem64[stack + frame.rep2] = t1
			else
				t1 = 1
				mem64[stack + frame.rep0] = t1
				t1 = 4
				mem64[stack + frame.rep1] = t1
				t1 = 8
				mem64[stack + frame.rep2] = t1
			end

			spos = 0
			dpos = 0

			// Main decode loop
			while spos <u slen do
				t0 = mem8[src + spos]
				spos += 1

				// Unpack token: lit_len = tok >> 5, off_code = (tok >> 3) & 3, ml_code = tok & 7
				a0 := t0
				a0 >>= 5
				t1 := t0
				t1 >>= 3
				t1 &= 3
				mem64[stack + frame.off_code] = t1
				t0 &= 7
				mem64[stack + frame.ml_code] = t0

				// dst_rem = dcap - dpos
				a3 = mem64[stack + frame.dcap]
				a3 -= dpos

				// Literal length extension
				if a0 == 7 then
					t1 = 255
					while t1 == 255 do
						if spos >=u slen then
							goto .aj_dec_fail
						end
						t1 = mem8[src + spos]
						spos += 1
						a0 += t1
						if a0 >u a3 then
							goto .aj_dec_fail
						end
					end
				end

				// Bounds-check and copy literals
				if a0 >u a3 then
					goto .aj_dec_fail
				end
				t0 := slen
				t0 -= spos
				if a0 >u t0 then
					goto .aj_dec_fail
				end

				if a0 >u 0 then
					a1 := src
					a1 += spos
					a2 := dst
					a2 += dpos
					t0 = 0
					while t0 <u a0 do
						t1 := a0
						t1 -= t0
						if t1 <u 8 then
							break
						end
						a3 = mem64[a1 + t0]
						mem64[a2 + t0] = a3
						t0 += 8
					end
					while t0 <u a0 do
						a3 = mem8[a1 + t0]
						mem8[a2 + t0] = a3
						t0 += 1
					end
					spos += a0
					dpos += a0
				end

				// Check final literal-only token rule (ml_code == 0)
				t0 = mem64[stack + frame.ml_code]
				if t0 == 0 then
					// Empty final token (lit_len == 0) is non-canonical trailing garbage
					if a0 == 0 then
						goto .aj_dec_fail
					end
					t1 = mem64[stack + frame.off_code]
					if t1 ~= 0 then
						goto .aj_dec_fail
					end
					a3 = mem64[stack + frame.dcap]
					if dpos ~= a3 then
						goto .aj_dec_fail
					end
					if spos ~= slen then
						goto .aj_dec_fail
					end
					break
				end

				// Resolve match offset and update 3-rep LRU
				t1 = mem64[stack + frame.off_code]
				if t1 == 0 then
					a1 = mem64[stack + frame.rep0]
				elseif t1 == 1 then
					a1 = mem64[stack + frame.rep1]
					a0 = mem64[stack + frame.rep0]
					mem64[stack + frame.rep0] = a1
					mem64[stack + frame.rep1] = a0
				elseif t1 == 2 then
					a1 = mem64[stack + frame.rep2]
					a0 = mem64[stack + frame.rep0]
					a2 = mem64[stack + frame.rep1]
					mem64[stack + frame.rep0] = a1
					mem64[stack + frame.rep1] = a0
					mem64[stack + frame.rep2] = a2
				else
					// Explicit offset: u16_le; if 0 -> u32_le (reject < 65536 non-canonical!)
					a0 := slen
					a0 -= spos
					if a0 <u 2 then
						goto .aj_dec_fail
					end
					a1 = mem16[src + spos]
					spos += 2
					if a1 == 0 then
						a0 := slen
						a0 -= spos
						if a0 <u 4 then
							goto .aj_dec_fail
						end
						a1 = mem32[src + spos]
						spos += 4
						movi @a2, 65536
						if a1 <u a2 then
							goto .aj_dec_fail
						end
					end
					a0 = mem64[stack + frame.rep0]
					a2 = mem64[stack + frame.rep1]
					mem64[stack + frame.rep0] = a1
					mem64[stack + frame.rep1] = a0
					mem64[stack + frame.rep2] = a2
				end

				// Strict offset validation: 1 <= off <= min(hist_pos + dpos, MAX_WINDOW)
				if a1 == 0 then
					goto .aj_dec_fail
				end
				movi @a2, MAX_WINDOW
				if a1 >u a2 then
					goto .aj_dec_fail
				end
				a2 = mem64[stack + frame.hpos]
				a2 += dpos
				if a1 >u a2 then
					goto .aj_dec_fail
				end

				// Resolve match length
				a3 = mem64[stack + frame.dcap]
				a3 -= dpos
				// t0 holds ml_code (1..7)
				if t0 <u 7 then
					a0 := t0
					a0 += 2
				else
					a0 = 9
					t1 = 255
					while t1 == 255 do
						if spos >=u slen then
							goto .aj_dec_fail
						end
						t1 = mem8[src + spos]
						spos += 1
						a0 += t1
						if a0 >u a3 then
							goto .aj_dec_fail
						end
					end
				end

				if a0 >u a3 then
					goto .aj_dec_fail
				end

				// Match copy: a0 = match_len (countdown), a1 = offset, a3 = dst_rem
				// m_dst = dst + dpos, m_src = m_dst - offset; advance dpos now.
				a2 := dst
				a2 += dpos
				t0 := a2
				t0 -= a1
				dpos += a0

				if a1 >=u 8 then
					// Fast 16B/8B wildcopy when dst_rem >= 32 && src_rem >= 32
					a1 := slen
					a1 -= spos
					if a3 >=u 32 then
						if a1 >=u 32 then
							while a0 >=u 16 do
								t1 = mem64[t0]
								mem64[a2] = t1
								t1 = mem64[t0 + 8]
								mem64[a2 + 8] = t1
								t0 += 16
								a2 += 16
								a0 -= 16
							end
							while a0 >=u 8 do
								t1 = mem64[t0]
								mem64[a2] = t1
								t0 += 8
								a2 += 8
								a0 -= 8
							end
							while a0 >u 0 do
								t1 = mem8[t0]
								mem8[a2] = t1
								t0 += 1
								a2 += 1
								a0 -= 1
							end
							continue
						end
					end
					// Safe 8-byte copy near end of buffer
					while a0 >=u 8 do
						t1 = mem64[t0]
						mem64[a2] = t1
						t0 += 8
						a2 += 8
						a0 -= 8
					end
					while a0 >u 0 do
						t1 = mem8[t0]
						mem8[a2] = t1
						t0 += 1
						a2 += 1
						a0 -= 1
					end
				elseif a1 == 1 then
					// 8-byte RLE broadcast for offset == 1
					t1 = mem8[t0]
					a3 := t1
					a3 <<= 8
					t1 |= a3
					a3 := t1
					a3 <<= 16
					t1 |= a3
					a3 := t1
					a3 <<= 32
					t1 |= a3
					while a0 >=u 8 do
						mem64[a2] = t1
						a2 += 8
						a0 -= 8
					end
					while a0 >u 0 do
						mem8[a2] = t1
						a2 += 1
						a0 -= 1
					end
				elseif a1 == 2 then
					// 8-byte broadcast for offset == 2
					t1 = mem16[t0]
					a3 := t1
					a3 <<= 16
					t1 |= a3
					a3 := t1
					a3 <<= 32
					t1 |= a3
					while a0 >=u 8 do
						mem64[a2] = t1
						a2 += 8
						t0 += 8
						a0 -= 8
					end
					while a0 >u 0 do
						t1 = mem8[t0]
						mem8[a2] = t1
						t0 += 1
						a2 += 1
						a0 -= 1
					end
				elseif a1 == 4 then
					// 8-byte broadcast for offset == 4
					t1 = mem32[t0]
					a3 := t1
					a3 <<= 32
					t1 |= a3
					while a0 >=u 8 do
						mem64[a2] = t1
						a2 += 8
						t0 += 8
						a0 -= 8
					end
					while a0 >u 0 do
						t1 = mem8[t0]
						mem8[a2] = t1
						t0 += 1
						a2 += 1
						a0 -= 1
					end
				else
					// Exact overlap copy for offset in {3, 5, 6, 7}
					while a0 >u 0 do
						t1 = mem8[t0]
						mem8[a2] = t1
						t0 += 1
						a2 += 1
						a0 -= 1
					end
				end
			end

			// Require exact consumption of both input and output
			a3 = mem64[stack + frame.dcap]
			if dpos ~= a3 then
				goto .aj_dec_fail
			end
			if spos ~= slen then
				goto .aj_dec_fail
			end

			// Persist repeat offsets if caller supplied rep_ptr
			t0 = mem64[stack + frame.rptr]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.rep0]
				mem32[t0] = t1
				t1 = mem64[stack + frame.rep1]
				mem32[t0 + 4] = t1
				t1 = mem64[stack + frame.rep2]
				mem32[t0 + 8] = t1
			end

			r0 := dpos
			r1 = 1
			goto .aj_dec_done

			.aj_dec_fail:
			r0 = 0
			r1 = 0
			.aj_dec_done:
		end
		ret
	end

end
