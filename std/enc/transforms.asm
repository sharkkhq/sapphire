// std/enc/transforms.asm — Layer 1: Freestanding Reversible Compression Pre-Transforms
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Includes: MTF, Delta, Shuffle, BCJ (x86 & AArch64), and O(n log n) BWT forward/inverse.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Caller-Owned Parameter Structs
// ============================================================================

struct BwtInvParams, layout=c
	src: ptr
	len: usize
	primary_idx: usize
	dst: ptr
	scratch: ptr
end

assert BwtInvParams.SIZE == 40
assert BwtInvParams.ALIGN == 8
assert BwtInvParams.src == 0
assert BwtInvParams.len == 8
assert BwtInvParams.primary_idx == 16
assert BwtInvParams.dst == 24
assert BwtInvParams.scratch == 32

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _bcj_x86_code
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _bcj_a64_code
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function mtf_encode(src: *const u8, len: usize, dst: *u8)
contract mtf_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function mtf_decode(src: *const u8, len: usize, dst: *u8)
contract mtf_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function delta_encode(src: *const u8, len: usize, dst: *u8, stride: usize)
contract delta_encode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function delta_decode(src: *const u8, len: usize, dst: *u8, stride: usize)
contract delta_decode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function shuffle_encode(src: *const u8, len: usize, dst: *u8, elem_size: usize)
contract shuffle_encode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function shuffle_decode(src: *const u8, len: usize, dst: *u8, elem_size: usize)
contract shuffle_decode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function bcj_x86_encode(buf: *u8, len: usize, start_ip: u32)
contract bcj_x86_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function bcj_x86_decode(buf: *u8, len: usize, start_ip: u32)
contract bcj_x86_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function bcj_a64_encode(buf: *u8, len: usize, start_pc: u32)
contract bcj_a64_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function bcj_a64_decode(buf: *u8, len: usize, start_pc: u32)
contract bcj_a64_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function bwt_scratch_size(len: usize): usize
contract bwt_scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function bwt_forward(src: *const u8, len: usize, dst: *u8, scratch: *u8): (usize, bool)
contract bwt_forward
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function bwt_inverse(params: *const BwtInvParams): bool
contract bwt_inverse
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Unsigned 64-bit quotient: q = a / b (b > 0).
_udiv64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0
		let tmp @ abi.t0, t1 @ abi.t1

		if_arch aarch64
			mov @t1, @a
			mov @tmp, @b
			udiv @q, @t1, @tmp
		elseif_arch x86_64
			mov @tmp, @b
			mov rax, @a
			xor edx, edx
			div @tmp
		end
		ret
	end

mtf_encode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, tbl @ abi.s3, i @ abi.s4
		let pos @ abi.arg0, sym @ abi.arg1, cur @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if len_in == 0 then
			ret
		end
		if src_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tbl_buf: u8[256]), align 16
			src := src_in
			len := len_in
			dst := dst_in
			addr_stack @tbl, frame.tbl_buf

			pos = 0
			while pos <u 256 do
				mem8[tbl + pos] = pos
				pos += 1
			end

			i = 0
			while i <u len do
				sym = mem8[src + i]
				pos = 0
				while pos <u 256 do
					cur = mem8[tbl + pos]
					if cur == sym then
						break
					end
					pos += 1
				end
				t0 := pos
				while t0 >u 0 do
					t1 := t0
					t1 -= 1
					cur = mem8[tbl + t1]
					mem8[tbl + t0] = cur
					t0 := t1
				end
				mem8[tbl] = sym
				mem8[dst + i] = pos
				i += 1
			end
		end
		ret
	end

mtf_decode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, tbl @ abi.s3, i @ abi.s4
		let pos @ abi.arg0, sym @ abi.arg1, cur @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if len_in == 0 then
			ret
		end
		if src_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tbl_buf: u8[256]), align 16
			src := src_in
			len := len_in
			dst := dst_in
			addr_stack @tbl, frame.tbl_buf

			pos = 0
			while pos <u 256 do
				mem8[tbl + pos] = pos
				pos += 1
			end

			i = 0
			while i <u len do
				pos = mem8[src + i]
				sym = mem8[tbl + pos]
				t0 := pos
				while t0 >u 0 do
					t1 := t0
					t1 -= 1
					cur = mem8[tbl + t1]
					mem8[tbl + t0] = cur
					t0 := t1
				end
				mem8[tbl] = sym
				mem8[dst + i] = sym
				i += 1
			end
		end
		ret
	end

delta_encode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, stride_in @ abi.arg3
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, stride @ abi.s3
		let i @ abi.t0, prev @ abi.t1, cur @ abi.arg0, b @ abi.arg1

		if len_in == 0 then
			ret
		end
		if stride_in == 0 then
			ret
		end
		if src_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			src := src_in
			len := len_in
			dst := dst_in
			stride := stride_in

			// Backwards pass for i >= stride (safe in-place when src == dst)
			if len >u stride then
				i := len
				while i >u stride do
					i -= 1
					cur = mem8[src + i]
					prev := i
					prev -= stride
					b = mem8[src + prev]
					cur -= b
					mem8[dst + i] = cur
				end
			end

			// Copy first min(len, stride) bytes
			prev := stride
			if len <u prev then
				prev := len
			end
			i = 0
			while i <u prev do
				cur = mem8[src + i]
				mem8[dst + i] = cur
				i += 1
			end
		end
		ret
	end

delta_decode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, stride_in @ abi.arg3
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, stride @ abi.s3
		let i @ abi.t0, prev @ abi.t1, cur @ abi.arg0, b @ abi.arg1

		if len_in == 0 then
			ret
		end
		if stride_in == 0 then
			ret
		end
		if src_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			src := src_in
			len := len_in
			dst := dst_in
			stride := stride_in

			prev := stride
			if len <u prev then
				prev := len
			end
			i = 0
			while i <u prev do
				cur = mem8[src + i]
				mem8[dst + i] = cur
				i += 1
			end

			while i <u len do
				cur = mem8[src + i]
				prev := i
				prev -= stride
				b = mem8[dst + prev]
				cur += b
				mem8[dst + i] = cur
				i += 1
			end
		end
		ret
	end

shuffle_encode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, esz_in @ abi.arg3
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, esz @ abi.s3, nel @ abi.s4
		let j @ abi.arg0, k @ abi.arg1, soff @ abi.arg2, doff @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let q @ abi.ret0

		if len_in == 0 then
			ret
		end
		if src_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := src_in
			len := len_in
			dst := dst_in
			esz := esz_in

			if esz <=u 1 then
				j = 0
				while j <u len do
					t0 = mem8[src + j]
					mem8[dst + j] = t0
					j += 1
				end
			elseif esz >u len then
				j = 0
				while j <u len do
					t0 = mem8[src + j]
					mem8[dst + j] = t0
					j += 1
				end
			else
				j := len
				k := esz
				invoke _udiv64
				nel := q

				j = 0
				soff = 0
				while j <u nel do
					k = 0
					doff := j
					while k <u esz do
						t0 := soff
						t0 += k
						t1 = mem8[src + t0]
						mem8[dst + doff] = t1
						doff += nel
						k += 1
					end
					soff += esz
					j += 1
				end

				// Copy trailing remainder bytes verbatim
				while soff <u len do
					t0 = mem8[src + soff]
					mem8[dst + soff] = t0
					soff += 1
				end
			end
		end
		ret
	end

shuffle_decode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, esz_in @ abi.arg3
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, esz @ abi.s3, nel @ abi.s4
		let j @ abi.arg0, k @ abi.arg1, soff @ abi.arg2, doff @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let q @ abi.ret0

		if len_in == 0 then
			ret
		end
		if src_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := src_in
			len := len_in
			dst := dst_in
			esz := esz_in

			if esz <=u 1 then
				j = 0
				while j <u len do
					t0 = mem8[src + j]
					mem8[dst + j] = t0
					j += 1
				end
			elseif esz >u len then
				j = 0
				while j <u len do
					t0 = mem8[src + j]
					mem8[dst + j] = t0
					j += 1
				end
			else
				j := len
				k := esz
				invoke _udiv64
				nel := q

				j = 0
				doff = 0
				while j <u nel do
					k = 0
					soff := j
					while k <u esz do
						t1 = mem8[src + soff]
						t0 := doff
						t0 += k
						mem8[dst + t0] = t1
						soff += nel
						k += 1
					end
					doff += esz
					j += 1
				end

				// Copy trailing remainder bytes verbatim
				while doff <u len do
					t0 = mem8[src + doff]
					mem8[dst + doff] = t0
					doff += 1
				end
			end
		end
		ret
	end

// Exact XZ/7z x86 E8/E9 BCJ filter (is_enc = 1 for encode, 0 for decode).
// 100% bijective on arbitrary byte sequences.
_bcj_x86_code:
	do
		let buf_in @ abi.arg0, len_in @ abi.arg1, ip_in @ abi.arg2, enc_in @ abi.arg3
		let buf @ abi.s0, limit @ abi.s1, pos @ abi.s2, pmask @ abi.s3, ppos @ abi.s4
		let src @ abi.arg1, dest @ abi.arg2, sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if buf_in == 0 then
			ret
		end
		if len_in <u 5 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ip_slot: u64, enc_slot: u64, has_prev: u64, bit_num: u64), align 16
			buf := buf_in
			limit := len_in
			limit -= 4
			t0 := ip_in
			t0 <<= 32
			t0 >>= 32
			mem64[stack + frame.ip_slot] = t0
			mem64[stack + frame.enc_slot] = enc_in
			t0 = 0
			mem64[stack + frame.has_prev] = t0
			pmask = 0
			ppos = 0
			pos = 0

			while pos <u limit do
				t0 = mem8[buf + pos]
				if t0 ~= 0xE8 then
					if t0 ~= 0xE9 then
						pos += 1
						continue
					end
				end

				t0 = mem64[stack + frame.has_prev]
				if t0 == 0 then
					pmask = 0
				else
					t1 := pos
					t1 -= ppos
					if t1 >u 3 then
						pmask = 0
					else
						sh := t1
						sh -= 1
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @pmask, cl
						elseif_arch aarch64
							lsl @pmask, @pmask, @sh
						end
						pmask &= 7
						if pmask ~= 0 then
							// allowed_status[8] = {1,1,1,0,1,0,0,0}: disallowed for 3,5,6,7
							// bit_number[8]     = {0,1,2,2,3,3,3,3}
							t0 = 1
							if pmask == 3 then
								t0 = 0
							elseif pmask >=u 5 then
								t0 = 0
							end
							if pmask == 1 then
								t1 = 1
							elseif pmask <=u 3 then
								t1 = 2
							else
								t1 = 3
							end
							if t0 == 0 then
								ppos := pos
								pmask <<= 1
								pmask |= 1
								pos += 1
								continue
							end
							src := pos
							src += 4
							src -= t1
							t0 = mem8[buf + src]
							if t0 == 0 then
								ppos := pos
								pmask <<= 1
								pmask |= 1
								pos += 1
								continue
							elseif t0 == 0xFF then
								ppos := pos
								pmask <<= 1
								pmask |= 1
								pos += 1
								continue
							end
						end
					end
				end

				ppos := pos
				t0 = 1
				mem64[stack + frame.has_prev] = t0

				t1 := pos
				t1 += 4
				t0 = mem8[buf + t1]
				if t0 == 0 then
					t1 = 1
				elseif t0 == 0xFF then
					t1 = 1
				else
					t1 = 0
				end

				if t1 == 0 then
					pmask <<= 1
					pmask |= 1
					pos += 1
					continue
				end

				// Load 32-bit LE operand at buf[pos+1..pos+4]
				t0 := pos
				t0 += 1
				src = mem32[buf + t0]

				// Compute bit_number[pmask] for retry loop
				if pmask == 0 then
					t0 = 0
				elseif pmask == 1 then
					t0 = 1
				elseif pmask <=u 3 then
					t0 = 2
				else
					t0 = 3
				end
				mem64[stack + frame.bit_num] = t0

				t1 = 1
				while t1 ~= 0 do
					t0 = mem64[stack + frame.ip_slot]
					t0 += pos
					t0 += 5
					dest := src
					sh = mem64[stack + frame.enc_slot]
					if sh ~= 0 then
						dest += t0
					else
						dest -= t0
					end
					dest <<= 32
					dest >>= 32

					if pmask == 0 then
						break
					end

					t0 = mem64[stack + frame.bit_num]
					t0 <<= 3
					sh = 24
					sh -= t0
					src := dest
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shr @src, cl
					elseif_arch aarch64
						lsr @src, @src, @sh
					end
					src &= 0xFF
					if src ~= 0 then
						if src ~= 0xFF then
							break
						end
					end

					// src = dest ^ ((1 << (32 - idx)) - 1)
					sh = 32
					sh -= t0
					src = 1
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @src, cl
					elseif_arch aarch64
						lsl @src, @src, @sh
					end
					src -= 1
					src ^= dest
				end

				// Store low 24 bits of dest and sign-extended bit 24 in byte 4
				t0 := dest
				t0 >>= 24
				t0 &= 1
				t1 = 0
				t1 -= t0
				t1 &= 0xFF
				t1 <<= 24
				dest <<= 40
				dest >>= 40
				dest |= t1

				t0 := pos
				t0 += 1
				mem32[buf + t0] = dest

				pos += 5
				pmask = 0
			end
		end
		ret
	end

bcj_x86_encode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 1
			invoke _bcj_x86_code
		end
		ret
	end

bcj_x86_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 0
			invoke _bcj_x86_code
		end
		ret
	end

// Exact XZ ARM64 BL (0x94000000) & ADRP (0x90000000) BCJ filter.
// 100% bijective on arbitrary byte sequences.
_bcj_a64_code:
	do
		let buf_in @ abi.arg0, len_in @ abi.arg1, pc_in @ abi.arg2, enc_in @ abi.arg3
		let buf @ abi.s0, limit @ abi.s1, pc @ abi.s2, is_enc @ abi.s3, i @ abi.s4
		let instr @ abi.arg0, val @ abi.arg1, m1 @ abi.arg2, m2 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if buf_in == 0 then
			ret
		end
		if len_in <u 4 then
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf := buf_in
			limit := len_in
			limit >>= 2
			limit <<= 2
			pc := pc_in
			pc <<= 32
			pc >>= 32
			is_enc := enc_in
			i = 0

			while i <u limit do
				instr = mem32[buf + i]

				// Check BL: (instr >> 26) == 0x25 (0x94000000 >> 26)
				t0 := instr
				t0 >>= 26
				if t0 == 0x25 then
					t1 := pc
					t1 += i
					t1 >>= 2
					val := instr
					if is_enc ~= 0 then
						val += t1
					else
						val -= t1
					end
					// Mask to low 26 bits and re-attach opcode 0x94000000
					val <<= 38
					val >>= 38
					t0 = 0x25
					t0 <<= 26
					val |= t0
					mem32[buf + i] = val
				else
					// Check ADRP: ((instr >> 24) & 0x9F) == 0x90
					t0 := instr
					t0 >>= 24
					m1 = 0x9F
					t0 &= m1
					if t0 == 0x90 then
						// Extract 21-bit signed page offset: ((instr >> 29) & 3) | ((instr >> 3) & 0x001FFFFC)
						val := instr
						val >>= 29
						val &= 3
						t0 := instr
						t0 >>= 3
						m1 = 1
						m1 <<= 21
						m1 -= 4
						t0 &= m1
						val |= t0

						// Check range: ((val + 0x00020000) & 0x001C0000) == 0
						m2 = 1
						m2 <<= 17
						t0 := val
						t0 += m2
						t0 >>= 18
						t0 &= 7
						if t0 == 0 then
							t1 := pc
							t1 += i
							t1 >>= 12
							if is_enc ~= 0 then
								val += t1
							else
								val -= t1
							end
							// Mask to 18 bits and sign-extend bit 17 to bits 20..18
							val <<= 46
							val >>= 46
							t0 := val
							t0 >>= 17
							t0 &= 1
							if t0 ~= 0 then
								t1 = 7
								t1 <<= 18
								val |= t1
							end

							// Repack into instr: clear bits 30:29 and 23:5 (keep bits 31, 28:24, 4:0)
							t0 := instr
							t0 >>= 24
							m2 = 0x9F
							t0 &= m2
							t0 <<= 24
							t1 := instr
							t1 &= 0x1F
							instr := t0
							instr |= t1

							t0 := val
							t0 &= 3
							t0 <<= 29
							instr |= t0

							t0 := val
							t0 &= m1
							t0 <<= 3
							instr |= t0

							mem32[buf + i] = instr
						end
					end
				end

				i += 4
			end
		end
		ret
	end

bcj_a64_encode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 1
			invoke _bcj_a64_code
		end
		ret
	end

bcj_a64_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 0
			invoke _bcj_a64_code
		end
		ret
	end

// Exact scratch bytes needed for bwt_forward and bwt_inverse: len * 20 + 1024
bwt_scratch_size:
	do
		let len @ abi.arg0
		let t0 @ abi.t0
		let res @ abi.ret0

		t0 := len
		t0 >>= 32
		if t0 ~= 0 then
			res = 0
			ret
		end
		t0 := len
		t0 <<= 4
		res := len
		res <<= 2
		res += t0
		res += 1024
		ret
	end

// O(n log n) worst-case prefix-doubling BWT forward transform.
// Scratch layout (all u32, size = 20*n + 1024):
//   sa:     [0 .. 4*n)
//   rk:     [4*n .. 8*n)
//   tmp_sa: [8*n .. 12*n)
//   tmp_rk: [12*n .. 16*n)
//   cnt:    [16*n .. 20*n + 1024)
bwt_forward:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, scr_in @ abi.arg3
		let n @ abi.s0, sa @ abi.s1, rk @ abi.s2, tsa @ abi.s3, trk @ abi.s4
		let cnt @ abi.arg0, i @ abi.arg1, p @ abi.arg2, c @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if len_in == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if src_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if dst_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if scr_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if len_in == 1 then
			t0 = mem8[src_in]
			mem8[dst_in] = t0
			r0 = 0
			r1 = 1
			ret
		end
		t0 := len_in
		t0 >>= 32
		if t0 ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, dst_p: u64, cnt_p: u64, h_val: u64, cls: u64, pidx: u64), align 16
			mem64[stack + frame.src_p] = src_in
			mem64[stack + frame.dst_p] = dst_in
			n := len_in

			t0 := n
			t0 <<= 2
			sa := scr_in
			rk := sa
			rk += t0
			tsa := rk
			tsa += t0
			trk := tsa
			trk += t0
			cnt := trk
			cnt += t0
			mem64[stack + frame.cnt_p] = cnt

			// Initial k=0 counting sort over 256 byte alphabet
			i = 0
			t0 = 0
			while i <u 256 do
				t1 := i
				t1 <<= 2
				mem32[cnt + t1] = t0
				i += 1
			end

			p = mem64[stack + frame.src_p]
			i = 0
			while i <u n do
				t0 = mem8[p + i]
				t0 <<= 2
				t1 = mem32[cnt + t0]
				t1 += 1
				mem32[cnt + t0] = t1
				i += 1
			end

			i = 1
			while i <u 256 do
				t0 := i
				t0 -= 1
				t0 <<= 2
				t1 = mem32[cnt + t0]
				t0 += 4
				c = mem32[cnt + t0]
				c += t1
				mem32[cnt + t0] = c
				i += 1
			end

			i := n
			while i >u 0 do
				i -= 1
				t0 = mem8[p + i]
				t0 <<= 2
				t1 = mem32[cnt + t0]
				t1 -= 1
				mem32[cnt + t0] = t1
				t1 <<= 2
				mem32[sa + t1] = i
			end

			// Initial equivalence classes
			t0 = mem32[sa]
			t0 <<= 2
			t1 = 0
			mem32[rk + t0] = t1
			c = 1
			i = 1
			while i <u n do
				t0 := i
				t0 <<= 2
				t1 = mem32[sa + t0]
				t0 -= 4
				cnt = mem32[sa + t0]
				t0 = mem8[p + t1]
				cnt = mem8[p + cnt]
				if t0 ~= cnt then
					c += 1
				end
				t0 := c
				t0 -= 1
				t1 <<= 2
				mem32[rk + t1] = t0
				i += 1
			end
			mem64[stack + frame.cls] = c

			// Doubling loop: h = 1, 2, 4, ... < n
			t0 = 1
			mem64[stack + frame.h_val] = t0

			while t0 <u n do
				c = mem64[stack + frame.cls]
				if c >=u n then
					break
				end

				// Step A: tmp_sa[i] = (sa[i] + n - h) % n
				cnt := t0
				i = 0
				while i <u n do
					t1 := i
					t1 <<= 2
					p = mem32[sa + t1]
					if p >=u cnt then
						p -= cnt
					else
						p += n
						p -= cnt
					end
					mem32[tsa + t1] = p
					i += 1
				end

				// Step B: counting sort tmp_sa by rk[p] (0..classes-1)
				cnt = mem64[stack + frame.cnt_p]
				i = 0
				t0 = 0
				while i <u c do
					t1 := i
					t1 <<= 2
					mem32[cnt + t1] = t0
					i += 1
				end

				i = 0
				while i <u n do
					t0 := i
					t0 <<= 2
					p = mem32[tsa + t0]
					p <<= 2
					t0 = mem32[rk + p]
					t0 <<= 2
					t1 = mem32[cnt + t0]
					t1 += 1
					mem32[cnt + t0] = t1
					i += 1
				end

				i = 1
				while i <u c do
					t0 := i
					t0 -= 1
					t0 <<= 2
					t1 = mem32[cnt + t0]
					t0 += 4
					p = mem32[cnt + t0]
					p += t1
					mem32[cnt + t0] = p
					i += 1
				end

				i := n
				while i >u 0 do
					i -= 1
					t0 := i
					t0 <<= 2
					p = mem32[tsa + t0]
					t0 := p
					t0 <<= 2
					t1 = mem32[rk + t0]
					t1 <<= 2
					t0 = mem32[cnt + t1]
					t0 -= 1
					mem32[cnt + t1] = t0
					t0 <<= 2
					mem32[sa + t0] = p
				end

				// Step C: compute new ranks in trk
				t0 = mem32[sa]
				t0 <<= 2
				t1 = 0
				mem32[trk + t0] = t1
				c = 1
				i = 1
				while i <u n do
					t0 := i
					t0 <<= 2
					p = mem32[sa + t0]
					t0 -= 4
					cnt = mem32[sa + t0]

					t0 := p
					t0 <<= 2
					t0 = mem32[rk + t0]
					t1 := cnt
					t1 <<= 2
					t1 = mem32[rk + t1]

					if t0 ~= t1 then
						c += 1
					else
						t0 = mem64[stack + frame.h_val]
						t1 := p
						t1 += t0
						if t1 >=u n then
							t1 -= n
						end
						cnt += t0
						if cnt >=u n then
							cnt -= n
						end
						t1 <<= 2
						t0 = mem32[rk + t1]
						cnt <<= 2
						t1 = mem32[rk + cnt]
						if t0 ~= t1 then
							c += 1
						end
					end

					t0 := c
					t0 -= 1
					t1 := p
					t1 <<= 2
					mem32[trk + t1] = t0
					i += 1
				end

				mem64[stack + frame.cls] = c
				// Swap rk <-> trk pointers (O(1))
				t0 := rk
				rk := trk
				trk := t0

				t0 = mem64[stack + frame.h_val]
				t0 <<= 1
				mem64[stack + frame.h_val] = t0
			end

			// Emit BWT output dst[i] = src[(sa[i] + n - 1) % n] and record primary_idx
			p = mem64[stack + frame.src_p]
			cnt = mem64[stack + frame.dst_p]
			t0 = 0
			mem64[stack + frame.pidx] = t0
			i = 0
			while i <u n do
				t0 := i
				t0 <<= 2
				t1 = mem32[sa + t0]
				if t1 == 0 then
					mem64[stack + frame.pidx] = i
					t1 := n
					t1 -= 1
				else
					t1 -= 1
				end
				t0 = mem8[p + t1]
				mem8[cnt + i] = t0
				i += 1
			end

			r0 = mem64[stack + frame.pidx]
			r1 = 1
		end
		ret
	end

// O(n) LF-mapping BWT inverse transform.
// Scratch layout: cnt[256] at [0..1024), lf[n] at [1024..1024 + 4*n).
bwt_inverse:
	do
		let par_in @ abi.arg0
		let src @ abi.s0, n @ abi.s1, dst @ abi.s2, cnt @ abi.s3, lf @ abi.s4
		let i @ abi.arg1, idx @ abi.arg2, sum @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if par_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pidx: u64), align 16
			src = mem64[par_in + BwtInvParams.src]
			n = mem64[par_in + BwtInvParams.len]
			idx = mem64[par_in + BwtInvParams.primary_idx]
			dst = mem64[par_in + BwtInvParams.dst]
			cnt = mem64[par_in + BwtInvParams.scratch]
			mem64[stack + frame.pidx] = idx

			t0 := n
			t0 >>= 32
			if n == 0 then
				res = 1
			elseif t0 ~= 0 then
				res = 0
			elseif src == 0 then
				res = 0
			elseif dst == 0 then
				res = 0
			elseif cnt == 0 then
				res = 0
			elseif idx >=u n then
				res = 0
			elseif n == 1 then
				t0 = mem8[src]
				mem8[dst] = t0
				res = 1
			else
				lf := cnt
				lf += 1024

				// Zero cnt[0..255]
				i = 0
				t0 = 0
				while i <u 256 do
					t1 := i
					t1 <<= 2
					mem32[cnt + t1] = t0
					i += 1
				end

				// Count byte frequencies
				i = 0
				while i <u n do
					t0 = mem8[src + i]
					t0 <<= 2
					t1 = mem32[cnt + t0]
					t1 += 1
					mem32[cnt + t0] = t1
					i += 1
				end

				// Exclusive prefix sums
				sum = 0
				i = 0
				while i <u 256 do
					t0 := i
					t0 <<= 2
					t1 = mem32[cnt + t0]
					mem32[cnt + t0] = sum
					sum += t1
					i += 1
				end

				// Build LF table
				i = 0
				while i <u n do
					t0 = mem8[src + i]
					t0 <<= 2
					t1 = mem32[cnt + t0]
					sum := t1
					sum += 1
					mem32[cnt + t0] = sum
					t0 := i
					t0 <<= 2
					mem32[lf + t0] = t1
					i += 1
				end

				// Reconstruct dst backwards
				idx = mem64[stack + frame.pidx]
				i := n
				while i >u 0 do
					i -= 1
					t0 = mem8[src + idx]
					mem8[dst + i] = t0
					t0 := idx
					t0 <<= 2
					idx = mem32[lf + t0]
				end

				res = 1
			end
		end
		ret
	end

end
