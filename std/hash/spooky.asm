// std/hash/spooky.asm — Layer 1: Bob Jenkins SpookyHash V2 (Hash32, Hash64, Hash128)
// Matches Bob Jenkins' official SpookyHash V2 specification bit-for-bit.
// Dependencies: none (freestanding, zero OS/syscalls, zero global mutable state, 0-byte import, pin-safe).
// Regions: rodata, text

module_version 1, 0, 0

SC_CONST = 0xDEADBEEFDEADBEEF

// ============================================================================
// Public Contracts & Hydro FFI Signatures
// ============================================================================

// hydro: function hash32(src: *const u8, len: usize, seed: u32): u32
contract hash32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function hash64(src: *const u8, len: usize, seed: u64): u64
contract hash64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function hash128(src: *const u8, len: usize, seed1_lo_hi: *u64, out16: *u8)
contract hash128
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _short_mix
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _short_end
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _rotl64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _spooky_mix
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _spooky_end_partial
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// ============================================================================
// Read-Only Data: Rotation Tables
// ============================================================================

region rodata, align=16
_mix_rots:
	byte 11, 32, 43, 31, 17, 28, 39, 57, 55, 54, 22, 46
_end_rots:
	byte 44, 15, 34, 21, 38, 33, 10, 13, 38, 53, 42, 54
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// _short_mix(arg0=st4_ptr) — st4 = {h0, h1, h2, h3}
_short_mix:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let st @ abi.arg0
			let w0_v @ abi.s0, w1_v @ abi.s1, w2_v @ abi.s2, w3_v @ abi.s3

			w0_v = mem64[st]
			w1_v = mem64[st + 8]
			w2_v = mem64[st + 16]
			w3_v = mem64[st + 24]

			// Step 0: rotl64(h2, 50); h2 += h3; h0 ^= h2
			if_arch aarch64
				ror @w2_v, @w2_v, 14
			elseif_arch x86
				rol @w2_v, 50
			end
			w2_v += w3_v
			w0_v ~= w2_v
			// Step 1: rotl64(h3, 52); h3 += h0; h1 ^= h3
			if_arch aarch64
				ror @w3_v, @w3_v, 12
			elseif_arch x86
				rol @w3_v, 52
			end
			w3_v += w0_v
			w1_v ~= w3_v
			// Step 2: rotl64(h0, 30); h0 += h1; h2 ^= h0
			if_arch aarch64
				ror @w0_v, @w0_v, 34
			elseif_arch x86
				rol @w0_v, 30
			end
			w0_v += w1_v
			w2_v ~= w0_v
			// Step 3: rotl64(h1, 41); h1 += h2; h3 ^= h1
			if_arch aarch64
				ror @w1_v, @w1_v, 23
			elseif_arch x86
				rol @w1_v, 41
			end
			w1_v += w2_v
			w3_v ~= w1_v
			// Step 4: rotl64(h2, 54); h2 += h3; h0 ^= h2
			if_arch aarch64
				ror @w2_v, @w2_v, 10
			elseif_arch x86
				rol @w2_v, 54
			end
			w2_v += w3_v
			w0_v ~= w2_v
			// Step 5: rotl64(h3, 48); h3 += h0; h1 ^= h3
			if_arch aarch64
				ror @w3_v, @w3_v, 16
			elseif_arch x86
				rol @w3_v, 48
			end
			w3_v += w0_v
			w1_v ~= w3_v
			// Step 6: rotl64(h0, 38); h0 += h1; h2 ^= h0
			if_arch aarch64
				ror @w0_v, @w0_v, 26
			elseif_arch x86
				rol @w0_v, 38
			end
			w0_v += w1_v
			w2_v ~= w0_v
			// Step 7: rotl64(h1, 37); h1 += h2; h3 ^= h1
			if_arch aarch64
				ror @w1_v, @w1_v, 27
			elseif_arch x86
				rol @w1_v, 37
			end
			w1_v += w2_v
			w3_v ~= w1_v
			// Step 8: rotl64(h2, 62); h2 += h3; h0 ^= h2
			if_arch aarch64
				ror @w2_v, @w2_v, 2
			elseif_arch x86
				rol @w2_v, 62
			end
			w2_v += w3_v
			w0_v ~= w2_v
			// Step 9: rotl64(h3, 34); h3 += h0; h1 ^= h3
			if_arch aarch64
				ror @w3_v, @w3_v, 30
			elseif_arch x86
				rol @w3_v, 34
			end
			w3_v += w0_v
			w1_v ~= w3_v
			// Step 10: rotl64(h0, 5); h0 += h1; h2 ^= h0
			if_arch aarch64
				ror @w0_v, @w0_v, 59
			elseif_arch x86
				rol @w0_v, 5
			end
			w0_v += w1_v
			w2_v ~= w0_v
			// Step 11: rotl64(h1, 36); h1 += h2; h3 ^= h1
			if_arch aarch64
				ror @w1_v, @w1_v, 28
			elseif_arch x86
				rol @w1_v, 36
			end
			w1_v += w2_v
			w3_v ~= w1_v

			mem64[st] = w0_v
			mem64[st + 8] = w1_v
			mem64[st + 16] = w2_v
			mem64[st + 24] = w3_v
		end
		ret
	end

// _short_end(arg0=st4_ptr) — st4 = {h0, h1, h2, h3}
_short_end:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let st @ abi.arg0
			let w0_v @ abi.s0, w1_v @ abi.s1, w2_v @ abi.s2, w3_v @ abi.s3

			w0_v = mem64[st]
			w1_v = mem64[st + 8]
			w2_v = mem64[st + 16]
			w3_v = mem64[st + 24]

			// Step 0: h3 ^= h2; h2 = rotl64(h2, 15); h3 += h2
			w3_v ~= w2_v
			if_arch aarch64
				ror @w2_v, @w2_v, 49
			elseif_arch x86
				rol @w2_v, 15
			end
			w3_v += w2_v
			// Step 1: h0 ^= h3; h3 = rotl64(h3, 52); h0 += h3
			w0_v ~= w3_v
			if_arch aarch64
				ror @w3_v, @w3_v, 12
			elseif_arch x86
				rol @w3_v, 52
			end
			w0_v += w3_v
			// Step 2: h1 ^= h0; h0 = rotl64(h0, 26); h1 += h0
			w1_v ~= w0_v
			if_arch aarch64
				ror @w0_v, @w0_v, 38
			elseif_arch x86
				rol @w0_v, 26
			end
			w1_v += w0_v
			// Step 3: h2 ^= h1; h1 = rotl64(h1, 51); h2 += h1
			w2_v ~= w1_v
			if_arch aarch64
				ror @w1_v, @w1_v, 13
			elseif_arch x86
				rol @w1_v, 51
			end
			w2_v += w1_v
			// Step 4: h3 ^= h2; h2 = rotl64(h2, 28); h3 += h2
			w3_v ~= w2_v
			if_arch aarch64
				ror @w2_v, @w2_v, 36
			elseif_arch x86
				rol @w2_v, 28
			end
			w3_v += w2_v
			// Step 5: h0 ^= h3; h3 = rotl64(h3, 9); h0 += h3
			w0_v ~= w3_v
			if_arch aarch64
				ror @w3_v, @w3_v, 55
			elseif_arch x86
				rol @w3_v, 9
			end
			w0_v += w3_v
			// Step 6: h1 ^= h0; h0 = rotl64(h0, 47); h1 += h0
			w1_v ~= w0_v
			if_arch aarch64
				ror @w0_v, @w0_v, 17
			elseif_arch x86
				rol @w0_v, 47
			end
			w1_v += w0_v
			// Step 7: h2 ^= h1; h1 = rotl64(h1, 54); h2 += h1
			w2_v ~= w1_v
			if_arch aarch64
				ror @w1_v, @w1_v, 10
			elseif_arch x86
				rol @w1_v, 54
			end
			w2_v += w1_v
			// Step 8: h3 ^= h2; h2 = rotl64(h2, 32); h3 += h2
			w3_v ~= w2_v
			if_arch aarch64
				ror @w2_v, @w2_v, 32
			elseif_arch x86
				rol @w2_v, 32
			end
			w3_v += w2_v
			// Step 9: h0 ^= h3; h3 = rotl64(h3, 25); h0 += h3
			w0_v ~= w3_v
			if_arch aarch64
				ror @w3_v, @w3_v, 39
			elseif_arch x86
				rol @w3_v, 25
			end
			w0_v += w3_v
			// Step 10: h1 ^= h0; h0 = rotl64(h0, 63); h1 += h0
			w1_v ~= w0_v
			if_arch aarch64
				ror @w0_v, @w0_v, 1
			elseif_arch x86
				rol @w0_v, 63
			end
			w1_v += w0_v

			mem64[st] = w0_v
			mem64[st + 8] = w1_v
			mem64[st + 16] = w2_v
			mem64[st + 24] = w3_v
		end
		ret
	end

// _rotl64(arg0=val, arg1=cnt) -> ret0=u64
_rotl64:
	do
		let val @ abi.arg0, cnt @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		t0 = cnt
		rv := val
		if_arch aarch64
			mov @t1, 64
			sub @t1, @t1, @t0
			rorv @rv, @rv, @t1
		elseif_arch x86
			mov rcx, @t0
			rol @rv, cl
		end
		ret
	end

// _spooky_mix(arg0=data12_ptr, arg1=st12_ptr)
_spooky_mix:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let data_p @ abi.s0, st_p @ abi.s1, idx @ abi.s2, rtbl @ abi.s3, sv @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			data_p = a0
			st_p = a1
			addr.near @rtbl, _mix_rots
			idx = 0
			while idx <u 12 do
				// s[i] += data[i]
				sv = mem64[st_p + idx * 8]
				t0 = mem64[data_p + idx * 8]
				sv += t0

				// i2 = (idx + 2) % 12, i10 = (idx + 10) % 12
				a0 = idx
				a0 += 2
				if a0 >=u 12 then
					a0 -= 12
				end
				a1 = idx
				a1 += 10
				if a1 >=u 12 then
					a1 -= 12
				end
				// s[i2] ^= s[i10]
				t0 = mem64[st_p + a0 * 8]
				t1 = mem64[st_p + a1 * 8]
				t0 ~= t1
				mem64[st_p + a0 * 8] = t0

				// i11 = (idx + 11) % 12, i1 = (idx + 1) % 12
				a2 = idx
				a2 += 11
				if a2 >=u 12 then
					a2 -= 12
				end
				a3 = idx
				a3 += 1
				if a3 >=u 12 then
					a3 -= 12
				end
				// s[i11] ^= s[i]
				t0 = mem64[st_p + a2 * 8]
				t0 ~= sv
				// s[i11] += s[i1] (compute before invoke _rotl64 clobbers volatile regs!)
				t1 = mem64[st_p + a3 * 8]
				t0 += t1
				mem64[st_p + a2 * 8] = t0
				// s[i] = rotl64(s[i], _mix_rots[idx])
				a0 = sv
				a1 = mem8[rtbl + idx]
				invoke _rotl64
				mem64[st_p + idx * 8] = rv

				idx += 1
			end
		end
		ret
	end

// _spooky_end_partial(arg0=st12_ptr)
_spooky_end_partial:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st_p @ abi.s0, idx @ abi.s1, rtbl @ abi.s2, sv @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			st_p = a0
			addr.near @rtbl, _end_rots
			idx = 0
			while idx <u 12 do
				// i11 = (idx + 11) % 12, i1 = (idx + 1) % 12, i2 = (idx + 2) % 12
				a0 = idx
				a0 += 11
				if a0 >=u 12 then
					a0 -= 12
				end
				a1 = idx
				a1 += 1
				if a1 >=u 12 then
					a1 -= 12
				end
				a2 = idx
				a2 += 2
				if a2 >=u 12 then
					a2 -= 12
				end

				// s[i11] += s[i1]
				t0 = mem64[st_p + a0 * 8]
				sv = mem64[st_p + a1 * 8]
				t0 += sv
				mem64[st_p + a0 * 8] = t0

				// s[i2] ^= s[i11]
				t1 = mem64[st_p + a2 * 8]
				t1 ~= t0
				mem64[st_p + a2 * 8] = t1

				// s[i1] = rotl64(s[i1], _end_rots[idx])
				a0 = sv
				a1 = mem8[rtbl + idx]
				invoke _rotl64
				// Recompute i1 = (idx + 1) % 12
				t0 = idx
				t0 += 1
				if t0 >=u 12 then
					t0 -= 12
				end
				mem64[st_p + t0 * 8] = rv

				idx += 1
			end
		end
		ret
	end

// hash128(arg0=src, arg1=len, arg2=seed1_lo_hi, arg3=out16)
hash128:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st12: u64[12], buf96: u8[96], orig_len: u64, out_p: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let src @ abi.s0, rem @ abi.s1, hv1 @ abi.s2, hv2 @ abi.s3, st_p @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1

			src = a0
			rem = a1
			mem64[stack + frame.orig_len] = rem
			hv1 = mem64[a2]
			hv2 = mem64[a2 + 8]
			mem64[stack + frame.out_p] = a3

			if rem <u 192 then
				// Short path: st12[0..3] = {c, d, a, b} = {SC_CONST, SC_CONST, hv1, hv2}
				addr_stack @st_p, frame.st12
				movi @t0, SC_CONST
				mem64[st_p] = t0
				mem64[st_p + 8] = t0
				mem64[st_p + 16] = hv1
				mem64[st_p + 24] = hv2

				if rem >u 15 then
					while rem >=u 32 do
						t0 = mem64[st_p]
						t1 = mem64[src]
						t0 += t1
						mem64[st_p] = t0

						t0 = mem64[st_p + 8]
						t1 = mem64[src + 8]
						t0 += t1
						mem64[st_p + 8] = t0

						a0 = st_p
						invoke _short_mix

						t0 = mem64[st_p + 16]
						t1 = mem64[src + 16]
						t0 += t1
						mem64[st_p + 16] = t0

						t0 = mem64[st_p + 24]
						t1 = mem64[src + 24]
						t0 += t1
						mem64[st_p + 24] = t0

						src += 32
						rem -= 32
					end
					if rem >=u 16 then
						t0 = mem64[st_p]
						t1 = mem64[src]
						t0 += t1
						mem64[st_p] = t0

						t0 = mem64[st_p + 8]
						t1 = mem64[src + 8]
						t0 += t1
						mem64[st_p + 8] = t0

						a0 = st_p
						invoke _short_mix

						src += 16
						rem -= 16
					end
				end

				// d += orig_len << 56
				t0 = mem64[stack + frame.orig_len]
				t0 <<= 56
				t1 = mem64[st_p + 8]
				t1 += t0
				mem64[st_p + 8] = t1

				if rem == 0 then
					movi @t0, SC_CONST
					t1 = mem64[st_p]
					t1 += t0
					mem64[st_p] = t1
					t1 = mem64[st_p + 8]
					t1 += t0
					mem64[st_p + 8] = t1
				else
					// Copy rem (1..15) bytes into zeroed buf96[0..15]
					addr_stack @a1, frame.buf96
					t0 = 0
					mem64[a1] = t0
					mem64[a1 + 8] = t0
					t0 = 0
					while t0 <u rem do
						t1 = mem8[src + t0]
						mem8[a1 + t0] = t1
						t0 += 1
					end
					t0 = mem64[st_p]
					t1 = mem64[a1]
					t0 += t1
					mem64[st_p] = t0
					t0 = mem64[st_p + 8]
					t1 = mem64[a1 + 8]
					t0 += t1
					mem64[st_p + 8] = t0
				end

				a0 = st_p
				invoke _short_end

				a3 = mem64[stack + frame.out_p]
				t0 = mem64[st_p]
				t1 = mem64[st_p + 8]
				mem64[a3] = t0
				mem64[a3 + 8] = t1
			else
				// Long path (len >= 192)
				addr_stack @st_p, frame.st12
				movi @t0, SC_CONST
				mem64[st_p] = hv1
				mem64[st_p + 8] = hv2
				mem64[st_p + 16] = t0
				mem64[st_p + 24] = hv1
				mem64[st_p + 32] = hv2
				mem64[st_p + 40] = t0
				mem64[st_p + 48] = hv1
				mem64[st_p + 56] = hv2
				mem64[st_p + 64] = t0
				mem64[st_p + 72] = hv1
				mem64[st_p + 80] = hv2
				mem64[st_p + 88] = t0

				while rem >=u 96 do
					a0 = src
					a1 = st_p
					invoke _spooky_mix
					src += 96
					rem -= 96
				end

				// Zero buf96, copy rem bytes (0..95), set buf96[95] = rem
				addr_stack @hv1, frame.buf96
				t0 = 0
				t1 = 0
				while t0 <u 12 do
					mem64[hv1 + t0 * 8] = t1
					t0 += 1
				end
				t0 = 0
				while t0 <u rem do
					t1 = mem8[src + t0]
					mem8[hv1 + t0] = t1
					t0 += 1
				end
				mem8[hv1 + 95] = rem

				// End: s[i] += buf96[i] for i = 0..11
				t0 = 0
				while t0 <u 12 do
					t1 = mem64[st_p + t0 * 8]
					a0 = mem64[hv1 + t0 * 8]
					t1 += a0
					mem64[st_p + t0 * 8] = t1
					t0 += 1
				end

				// EndPartial x 3
				a0 = st_p
				invoke _spooky_end_partial
				a0 = st_p
				invoke _spooky_end_partial
				a0 = st_p
				invoke _spooky_end_partial

				a3 = mem64[stack + frame.out_p]
				t0 = mem64[st_p]
				t1 = mem64[st_p + 8]
				mem64[a3] = t0
				mem64[a3 + 8] = t1
			end
		end
		ret
	end

// hash64(arg0=src, arg1=len, arg2=seed) -> ret0=u64
hash64:
	do
		frame save abi.lr, locals(seed_pair: u64[2], out_pair: u64[2]), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0

			mem64[stack + frame.seed_pair] = a2
			mem64[stack + frame.seed_pair + 8] = a2
			addr_stack @a2, frame.seed_pair
			addr_stack @a3, frame.out_pair
			invoke hash128
			rv = mem64[stack + frame.out_pair]
		end
		ret
	end

// hash32(arg0=src, arg1=len, arg2=seed) -> ret0=u32
hash32:
	do
		frame save abi.lr, align 16
			let a2 @ abi.arg2, rv @ abi.ret0
			a2:32 = a2:32
			invoke hash64
			rv:32 = rv:32
		end
		ret
	end
end
