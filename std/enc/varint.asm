// std/enc/varint.asm — Layer 1: Freestanding Variable-Length Integer & Prefix Codings
// Dependencies: std/enc/bitstream.asm ONLY (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function zigzag_encode(v: i64): u64
contract zigzag_encode
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function zigzag_decode(u: u64): i64
contract zigzag_decode
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function uleb128_encode(v: u64, dst: *u8, dst_cap: usize): (usize, bool)
contract uleb128_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function uleb128_decode(src: *const u8, src_len: usize): (u64, usize)
contract uleb128_decode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function sleb128_encode(v: i64, dst: *u8, dst_cap: usize): (usize, bool)
contract sleb128_encode
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function sleb128_decode(src: *const u8, src_len: usize): (i64, usize)
contract sleb128_decode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function elias_gamma_write(bw: *bs.BitWriter, v: u64): bool
contract elias_gamma_write
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function elias_gamma_read(br: *bs.BitReader): (u64, bool)
contract elias_gamma_read
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function elias_delta_write(bw: *bs.BitWriter, v: u64): bool
contract elias_delta_write
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function elias_delta_read(br: *bs.BitReader): (u64, bool)
contract elias_delta_read
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// hydro: function rice_write(bw: *bs.BitWriter, v: u64, k: u32): bool
contract rice_write
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function rice_read(br: *bs.BitReader, k: u32): (u64, bool)
contract rice_read
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function streamvbyte_encode(vals: *const u32, count: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract streamvbyte_encode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function streamvbyte_decode(src: *const u8, src_len: usize, dst: *u32, count: usize): (usize, bool)
contract streamvbyte_decode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function uleb128_prefixed_read(src: *const u8, src_len: usize): (usize, usize)
contract uleb128_prefixed_read
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.s0, flags
	stack_max 96
	stack_net 0
end

// hydro: function uleb128_prefixed_write(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract uleb128_prefixed_write
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, flags
	stack_max 144
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

zigzag_encode:
	do
		let v @ abi.arg0
		let s @ abi.t0, x @ abi.t1
		let res @ abi.ret0

		s := v
		s >>= 63
		x = 0
		x -= s
		s := v
		s <<= 1
		s ^= x
		res := s
		ret
	end

zigzag_decode:
	do
		let u @ abi.arg0
		let lsb @ abi.t0, neg @ abi.t1
		let res @ abi.ret0

		lsb := u
		lsb &= 1
		neg = 0
		neg -= lsb
		lsb := u
		lsb >>= 1
		lsb ^= neg
		res := lsb
		ret
	end

uleb128_encode:
	do
		let v_in @ abi.arg0, dst_in @ abi.arg1, cap_in @ abi.arg2
		let dst @ abi.s0, dcap @ abi.s1, pos @ abi.s2
		let v @ abi.t0, b @ abi.t1, cont @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dst_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if cap_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			dst := dst_in
			dcap := cap_in
			v := v_in
			pos = 0
			r0 = 0
			r1 = 0
			cont = 1
			while cont ~= 0 do
				if pos >=u dcap then
					r0 = 0
					r1 = 0
					break
				end
				b := v
				b &= 0x7F
				v >>= 7
				if v ~= 0 then
					b |= 0x80
				end
				mem8[dst + pos] = b
				pos += 1
				if v == 0 then
					r0 := pos
					r1 = 1
					break
				end
			end
		end
		ret
	end

uleb128_decode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1
		let src @ abi.s0, slen @ abi.s1, val @ abi.s2, pos @ abi.s3
		let sh @ abi.arg3, b @ abi.t0, low @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if src_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if len_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			src := src_in
			slen := len_in
			val = 0
			pos = 0
			sh = 0
			r0 = 0
			r1 = 0

			while pos <u slen do
				b = mem8[src + pos]
				pos += 1
				if sh == 63 then
					if b >u 1 then
						r0 = 0
						r1 = 0
						break
					end
					low := b
					low <<= 63
					val |= low
					r0 := val
					r1 := pos
					break
				end
				low := b
				low &= 0x7F
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @low, cl
				elseif_arch aarch64
					lsl @low, @low, @sh
				end
				val |= low
				b &= 0x80
				if b == 0 then
					r0 := val
					r1 := pos
					break
				end
				sh += 7
			end
		end
		ret
	end

sleb128_encode:
	do
		let v_in @ abi.arg0, dst_in @ abi.arg1, cap_in @ abi.arg2
		let dst @ abi.s0, dcap @ abi.s1, pos @ abi.s2
		let v @ abi.t0, b @ abi.t1, tmp @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dst_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if cap_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			dst := dst_in
			dcap := cap_in
			v := v_in
			pos = 0
			r0 = 0
			r1 = 0
			while pos <u dcap do
				b := v
				b &= 0x7F
				// Arithmetic right shift v by 7 (portable)
				tmp := v
				tmp >>= 63
				v >>= 7
				if tmp ~= 0 then
					tmp = -1
					tmp <<= 57
					v |= tmp
				end
				// Done if (v == 0 && (b & 0x40) == 0) || (v == -1 && (b & 0x40) != 0)
				tmp := b
				tmp &= 0x40
				if v == 0 then
					if tmp == 0 then
						mem8[dst + pos] = b
						pos += 1
						r0 := pos
						r1 = 1
						break
					end
				else
					r0 := v
					r0 += 1
					if r0 == 0 then
						if tmp ~= 0 then
							mem8[dst + pos] = b
							pos += 1
							r0 := pos
							r1 = 1
							break
						end
					end
				end
				b |= 0x80
				mem8[dst + pos] = b
				pos += 1
			end
			if r1 == 0 then
				r0 = 0
			end
		end
		ret
	end

sleb128_decode:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1
		let src @ abi.s0, slen @ abi.s1, val @ abi.s2, pos @ abi.s3
		let sh @ abi.arg3, b @ abi.t0, low @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if src_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if len_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			src := src_in
			slen := len_in
			val = 0
			pos = 0
			sh = 0
			r0 = 0
			r1 = 0

			while pos <u slen do
				b = mem8[src + pos]
				pos += 1
				if sh == 63 then
					if b == 0 then
						r0 := val
						r1 := pos
						break
					elseif b == 0x7F then
						low = 1
						low <<= 63
						val |= low
						r0 := val
						r1 := pos
						break
					else
						r0 = 0
						r1 = 0
						break
					end
				end
				low := b
				low &= 0x7F
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @low, cl
				elseif_arch aarch64
					lsl @low, @low, @sh
				end
				val |= low
				sh += 7
				low := b
				low &= 0x80
				if low == 0 then
					b &= 0x40
					if b ~= 0 then
						if sh <u 64 then
							low = -1
							if_arch x86
								if_abi win64_x64
									mov rcx, @sh
								else
								end
								shl @low, cl
							elseif_arch aarch64
								lsl @low, @low, @sh
							end
							val |= low
						end
					end
					r0 := val
					r1 := pos
					break
				end
			end
		end
		ret
	end

elias_gamma_write:
	do
		let bw_in @ abi.arg0, v_in @ abi.arg1
		let bw @ abi.s0, v @ abi.s1, n @ abi.s2, ok @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0
		let res @ abi.ret0

		if bw_in == 0 then
			res = 0
			ret
		end
		if v_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			bw := bw_in
			v := v_in
			// n = floor(log2(v))
			n = 0
			tmp := v
			tmp >>= 1
			while tmp ~= 0 do
				n += 1
				tmp >>= 1
			end

			ok = 1
			// Write n zero bits
			if n >u 32 then
				a0 := bw
				a1 = 0
				a2 = 32
				invoke bs.write_msb
				if res == 0 then
					ok = 0
				else
					a0 := bw
					a1 = 0
					a2 := n
					a2 -= 32
					invoke bs.write_msb
					if res == 0 then
						ok = 0
					end
				end
			elseif n >u 0 then
				a0 := bw
				a1 = 0
				a2 := n
				invoke bs.write_msb
				if res == 0 then
					ok = 0
				end
			end

			// Write (n + 1) bits of v (MSB first)
			if ok ~= 0 then
				tmp := n
				tmp += 1
				if tmp <=u 32 then
					a0 := bw
					a1 := v
					a2 := tmp
					invoke bs.write_msb
					if res == 0 then
						ok = 0
					end
				else
					a0 := bw
					a1 := v
					a1 >>= 32
					a2 := tmp
					a2 -= 32
					invoke bs.write_msb
					if res == 0 then
						ok = 0
					else
						a0 := bw
						a1 := v
						a2 = 32
						invoke bs.write_msb
						if res == 0 then
							ok = 0
						end
					end
				end
			end
			res := ok
		end
		ret
	end

elias_gamma_read:
	do
		let br_in @ abi.arg0
		let br @ abi.s0, n @ abi.s1, hi @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, sh @ abi.arg3
		let tmp @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		if br_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			br := br_in
			n = 0
			hi = 0
			// Count leading 0 bits until 1 bit
			while n <u 64 do
				a0 := br
				a1 = 1
				invoke bs.read_msb
				if r1 == 0 then
					n = 65
					break
				end
				if r0 ~= 0 then
					break
				end
				n += 1
				if n >=u 64 then
					n = 65
					break
				end
			end

			if n == 0 then
				r0 = 1
				r1 = 1
			elseif n <=u 32 then
				a0 := br
				a1 := n
				invoke bs.read_msb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				else
					tmp = 1
					sh := n
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @tmp, cl
					elseif_arch aarch64
						lsl @tmp, @tmp, @sh
					end
					r0 |= tmp
					r1 = 1
				end
			elseif n <u 64 then
				a0 := br
				a1 := n
				a1 -= 32
				invoke bs.read_msb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				else
					hi := r0
					a0 := br
					a1 = 32
					invoke bs.read_msb
					if r1 == 0 then
						r0 = 0
						r1 = 0
					else
						hi <<= 32
						hi |= r0
						tmp = 1
						sh := n
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @tmp, cl
						elseif_arch aarch64
							lsl @tmp, @tmp, @sh
						end
						hi |= tmp
						r0 := hi
						r1 = 1
					end
				end
			else
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

elias_delta_write:
	do
		let bw_in @ abi.arg0, v_in @ abi.arg1
		let bw @ abi.s0, v @ abi.s1, n @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0
		let res @ abi.ret0

		if bw_in == 0 then
			res = 0
			ret
		end
		if v_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			bw := bw_in
			v := v_in
			n = 0
			tmp := v
			tmp >>= 1
			while tmp ~= 0 do
				n += 1
				tmp >>= 1
			end

			a0 := bw
			a1 := n
			a1 += 1
			invoke elias_gamma_write
			if res ~= 0 then
				if n == 0 then
					res = 1
				elseif n <=u 32 then
					a0 := bw
					a1 := v
					a2 := n
					invoke bs.write_msb
				else
					a0 := bw
					a1 := v
					a1 >>= 32
					a2 := n
					a2 -= 32
					invoke bs.write_msb
					if res ~= 0 then
						a0 := bw
						a1 := v
						a2 = 32
						invoke bs.write_msb
					end
				end
			end
		end
		ret
	end

elias_delta_read:
	do
		let br_in @ abi.arg0
		let br @ abi.s0, n @ abi.s1, hi @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, sh @ abi.arg3
		let tmp @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		if br_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			br := br_in
			a0 := br
			invoke elias_gamma_read
			if r1 == 0 then
				r0 = 0
				r1 = 0
			elseif r0 == 0 then
				r0 = 0
				r1 = 0
			elseif r0 >u 64 then
				r0 = 0
				r1 = 0
			else
				n := r0
				n -= 1
				if n == 0 then
					r0 = 1
					r1 = 1
				elseif n <=u 32 then
					a0 := br
					a1 := n
					invoke bs.read_msb
					if r1 == 0 then
						r0 = 0
						r1 = 0
					else
						tmp = 1
						sh := n
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @tmp, cl
						elseif_arch aarch64
							lsl @tmp, @tmp, @sh
						end
						r0 |= tmp
						r1 = 1
					end
				else
					a0 := br
					a1 := n
					a1 -= 32
					invoke bs.read_msb
					if r1 == 0 then
						r0 = 0
						r1 = 0
					else
						hi := r0
						a0 := br
						a1 = 32
						invoke bs.read_msb
						if r1 == 0 then
							r0 = 0
							r1 = 0
						else
							hi <<= 32
							hi |= r0
							tmp = 1
							sh := n
							if_arch x86
								if_abi win64_x64
									mov rcx, @sh
								else
								end
								shl @tmp, cl
							elseif_arch aarch64
								lsl @tmp, @tmp, @sh
							end
							hi |= tmp
							r0 := hi
							r1 = 1
						end
					end
				end
			end
		end
		ret
	end

rice_write:
	do
		let bw_in @ abi.arg0, v_in @ abi.arg1, k_in @ abi.arg2
		let bw @ abi.s0, v @ abi.s1, k @ abi.s2, q @ abi.s3, ok @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, sh @ abi.arg3
		let tmp @ abi.t0
		let res @ abi.ret0

		tmp := k_in
		tmp <<= 32
		tmp >>= 32
		if bw_in == 0 then
			res = 0
			ret
		end
		if tmp >u 63 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			bw := bw_in
			v := v_in
			k := tmp
			q := v
			sh := k
			if_arch x86
				if_abi win64_x64
					mov rcx, @sh
				else
				end
				shr @q, cl
			elseif_arch aarch64
				lsr @q, @q, @sh
			end

			ok = 1
			// Write q unary 0 bits in chunks of up to 32
			while q >=u 32 do
				a0 := bw
				a1 = 0
				a2 = 32
				invoke bs.write_msb
				if res == 0 then
					ok = 0
					break
				end
				q -= 32
			end
			if ok ~= 0 then
				if q >u 0 then
					a0 := bw
					a1 = 0
					a2 := q
					invoke bs.write_msb
					if res == 0 then
						ok = 0
					end
				end
			end
			// Write terminating 1 bit
			if ok ~= 0 then
				a0 := bw
				a1 = 1
				a2 = 1
				invoke bs.write_msb
				if res == 0 then
					ok = 0
				end
			end
			// Write k remainder bits (MSB first)
			if ok ~= 0 then
				if k >u 0 then
					if k <=u 32 then
						a0 := bw
						a1 := v
						a2 := k
						invoke bs.write_msb
						if res == 0 then
							ok = 0
						end
					else
						a0 := bw
						a1 := v
						a1 >>= 32
						a2 := k
						a2 -= 32
						invoke bs.write_msb
						if res == 0 then
							ok = 0
						else
							a0 := bw
							a1 := v
							a2 = 32
							invoke bs.write_msb
							if res == 0 then
								ok = 0
							end
						end
					end
				end
			end
			res := ok
		end
		ret
	end

rice_read:
	do
		let br_in @ abi.arg0, k_in @ abi.arg1
		let br @ abi.s0, k @ abi.s1, q @ abi.s2, max_q @ abi.s3, hi @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, sh @ abi.arg3
		let tmp @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		tmp := k_in
		tmp <<= 32
		tmp >>= 32
		if br_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if tmp >u 63 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			br := br_in
			k := tmp
			max_q = -1
			sh := k
			if_arch x86
				if_abi win64_x64
					mov rcx, @sh
				else
				end
				shr @max_q, cl
			elseif_arch aarch64
				lsr @max_q, @max_q, @sh
			end

			q = 0
			hi = 1
			while hi ~= 0 do
				a0 := br
				a1 = 1
				invoke bs.read_msb
				if r1 == 0 then
					hi = 0
					break
				end
				if r0 ~= 0 then
					break
				end
				if q >=u max_q then
					hi = 0
					break
				end
				q += 1
			end

			if hi == 0 then
				r0 = 0
				r1 = 0
			elseif k == 0 then
				r0 := q
				r1 = 1
			elseif k <=u 32 then
				a0 := br
				a1 := k
				invoke bs.read_msb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				else
					sh := k
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @q, cl
					elseif_arch aarch64
						lsl @q, @q, @sh
					end
					q |= r0
					r0 := q
					r1 = 1
				end
			else
				a0 := br
				a1 := k
				a1 -= 32
				invoke bs.read_msb
				if r1 == 0 then
					r0 = 0
					r1 = 0
				else
					hi := r0
					a0 := br
					a1 = 32
					invoke bs.read_msb
					if r1 == 0 then
						r0 = 0
						r1 = 0
					else
						hi <<= 32
						hi |= r0
						sh := k
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @q, cl
						elseif_arch aarch64
							lsl @q, @q, @sh
						end
						q |= hi
						r0 := q
						r1 = 1
					end
				end
			end
		end
		ret
	end

streamvbyte_encode:
	do
		let vals_in @ abi.arg0, cnt_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
		let vals @ abi.s0, cnt @ abi.s1, dst @ abi.s2, i @ abi.s3, dpos @ abi.s4
		let cbyte @ abi.arg1, v @ abi.arg2, sh @ abi.arg3
		let nbytes @ abi.t0, tmp @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if cnt_in == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if vals_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if dst_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cap_slot: u64, ok_slot: u64), align 16
			vals := vals_in
			cnt := cnt_in
			dst := dst_in
			mem64[stack + frame.cap_slot] = cap_in

			// ctrl_len = ((cnt - 1) >> 2) + 1
			dpos := cnt
			dpos -= 1
			dpos >>= 2
			dpos += 1

			tmp = mem64[stack + frame.cap_slot]
			if dpos >u tmp then
				r0 = 0
				r1 = 0
			else
				// Zero control bytes
				i = 0
				tmp = 0
				while i <u dpos do
					mem8[dst + i] = tmp
					i += 1
				end

				tmp = 1
				mem64[stack + frame.ok_slot] = tmp
				i = 0
				while i <u cnt do
					tmp := i
					tmp <<= 2
					v = mem32[vals + tmp]
					nbytes = 1
					tmp := v
					tmp >>= 8
					if tmp ~= 0 then
						nbytes = 2
						tmp >>= 8
						if tmp ~= 0 then
							nbytes = 3
							tmp >>= 8
							if tmp ~= 0 then
								nbytes = 4
							end
						end
					end

					tmp = mem64[stack + frame.cap_slot]
					tmp -= dpos
					if tmp <u nbytes then
						tmp = 0
						mem64[stack + frame.ok_slot] = tmp
						break
					end

					// Update 2-bit code in control byte dst[i >> 2]
					tmp := i
					tmp >>= 2
					cbyte = mem8[dst + tmp]
					sh := i
					sh &= 3
					sh <<= 1
					tmp := nbytes
					tmp -= 1
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @tmp, cl
					elseif_arch aarch64
						lsl @tmp, @tmp, @sh
					end
					cbyte |= tmp
					tmp := i
					tmp >>= 2
					mem8[dst + tmp] = cbyte

					// Write nbytes little-endian bytes of v
					while nbytes >u 0 do
						mem8[dst + dpos] = v
						dpos += 1
						v >>= 8
						nbytes -= 1
					end

					i += 1
				end

				tmp = mem64[stack + frame.ok_slot]
				if tmp == 0 then
					r0 = 0
					r1 = 0
				else
					r0 := dpos
					r1 = 1
				end
			end
		end
		ret
	end

streamvbyte_decode:
	do
		let src_in @ abi.arg0, slen_in @ abi.arg1, dst_in @ abi.arg2, cnt_in @ abi.arg3
		let src @ abi.s0, dst @ abi.s1, cnt @ abi.s2, i @ abi.s3, dpos @ abi.s4
		let v @ abi.arg1, b @ abi.arg2, sh @ abi.arg3
		let nbytes @ abi.t0, tmp @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if cnt_in == 0 then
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

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen_slot: u64, ok_slot: u64), align 16
			src := src_in
			mem64[stack + frame.slen_slot] = slen_in
			dst := dst_in
			cnt := cnt_in

			// ctrl_len = ((cnt - 1) >> 2) + 1
			dpos := cnt
			dpos -= 1
			dpos >>= 2
			dpos += 1

			tmp = mem64[stack + frame.slen_slot]
			if tmp <u dpos then
				r0 = 0
				r1 = 0
			else
				tmp = 1
				mem64[stack + frame.ok_slot] = tmp
				i = 0
				while i <u cnt do
					tmp := i
					tmp >>= 2
					nbytes = mem8[src + tmp]
					sh := i
					sh &= 3
					sh <<= 1
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shr @nbytes, cl
					elseif_arch aarch64
						lsr @nbytes, @nbytes, @sh
					end
					nbytes &= 3
					nbytes += 1

					tmp = mem64[stack + frame.slen_slot]
					tmp -= dpos
					if tmp <u nbytes then
						tmp = 0
						mem64[stack + frame.ok_slot] = tmp
						break
					end

					v = 0
					sh = 0
					while nbytes >u 0 do
						b = mem8[src + dpos]
						dpos += 1
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @b, cl
						elseif_arch aarch64
							lsl @b, @b, @sh
						end
						v |= b
						sh += 8
						nbytes -= 1
					end

					tmp := i
					tmp <<= 2
					mem32[dst + tmp] = v
					i += 1
				end

				tmp = mem64[stack + frame.ok_slot]
				if tmp == 0 then
					r0 = 0
					r1 = 0
				else
					r0 := dpos
					r1 = 1
				end
			end
		end
		ret
	end

// Read a ULEB128 byte-length prefix and validate it against bytes remaining in
// the supplied slice. Returns (payload_len, prefix_bytes), or (0, 0) for an
// incomplete/invalid prefix or truncated payload. Bytes after the payload are
// allowed; the caller advances the prefix pointer by prefix_bytes + payload_len.
uleb128_prefixed_read:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1
		let value @ abi.ret0, prefix @ abi.ret1
		let len @ abi.s0, remaining @ abi.t0
		frame save abi.lr, abi.s0, align 16
			len := len_in
			invoke uleb128_decode
			if prefix == 0 then
				value = 0
				goto .done
			end
			remaining := len
			remaining -= prefix
			if remaining <u value then
				value = 0
				prefix = 0
			end
			.done:
		end
		ret
	end

// Atomically encode [prefix][payload]. The destination is unchanged when the
// destination capacity is too small; success returns (prefix_bytes + src_len, 1),
// failure returns (0, 0). Length arithmetic is integer-only and never overreads src.
uleb128_prefixed_write:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1, dst_in @ abi.arg2, cap_in @ abi.arg3
		let used @ abi.ret0, ok @ abi.ret1
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, cap @ abi.s3, prefix @ abi.s4
		let available @ abi.t0, i @ abi.t1, octet @ abi.arg3, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(encoded: u8[16]), align 16
			src := src_in
			len := len_in
			dst := dst_in
			cap := cap_in
			if dst == 0 then
				used = 0
				ok = 0
				goto .done
			end
			if len ~= 0 then
				if src == 0 then
					used = 0
					ok = 0
					goto .done
				end
			end
			a0 := len
			addr_stack @a1, frame.encoded
			a2 = 16
			invoke uleb128_encode
			if ok == 0 then
				used = 0
				goto .done
			end
			prefix := used
			if prefix >u cap then
				used = 0
				ok = 0
				goto .done
			end
			available := cap
			available -= prefix
			if len >u available then
				used = 0
				ok = 0
				goto .done
			end
			// Move the payload before publishing the prefix. Either slice can
			// overlap the other, including a destination below the source.
			available := dst
			available += prefix
			if available <u src then
				i = 0
				while i <u len do
					octet = mem8[src + i]
					mem8[available + i] = octet
					i += 1
				end
			else
				i := len
				while i ~= 0 do
					i -= 1
					octet = mem8[src + i]
					mem8[available + i] = octet
				end
			end
			addr_stack @available, frame.encoded
			i = 0
			while i <u prefix do
				octet = mem8[available + i]
				mem8[dst + i] = octet
				i += 1
			end
			used := prefix
			used += len
			ok = 1
			.done:
		end
		ret
	end

end
