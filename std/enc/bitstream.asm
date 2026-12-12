// std/enc/bitstream.asm — Layer 1: Freestanding MSB/LSB Bitstream Reader & Writer
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`), caller-owned structs.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Caller-Owned State Structs
// ============================================================================

struct BitReader, layout=c
	src: ptr
	byte_len: usize
	byte_pos: usize
	bit_buf: u64
	bit_count: u32
	eof: u32
end

assert BitReader.SIZE == 40
assert BitReader.ALIGN == 8
assert BitReader.src == 0
assert BitReader.byte_len == 8
assert BitReader.byte_pos == 16
assert BitReader.bit_buf == 24
assert BitReader.bit_count == 32
assert BitReader.eof == 36

struct BitWriter, layout=c
	dst: ptr
	byte_cap: usize
	byte_pos: usize
	bit_buf: u64
	bit_count: u32
	overflow: u32
end

assert BitWriter.SIZE == 40
assert BitWriter.ALIGN == 8
assert BitWriter.dst == 0
assert BitWriter.byte_cap == 8
assert BitWriter.byte_pos == 16
assert BitWriter.bit_buf == 24
assert BitWriter.bit_count == 32
assert BitWriter.overflow == 36

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function reader_init(br: *BitReader, src: *const u8, byte_len: usize)
contract reader_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function bits_remaining(br: *const BitReader): u64
contract bits_remaining
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function peek_msb(br: *BitReader, nbits: u32): (u32, bool)
contract peek_msb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// hydro: function read_msb(br: *BitReader, nbits: u32): (u32, bool)
contract read_msb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// hydro: function peek_lsb(br: *BitReader, nbits: u32): (u32, bool)
contract peek_lsb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function read_lsb(br: *BitReader, nbits: u32): (u32, bool)
contract read_lsb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function skip_msb(br: *BitReader, nbits: u32): bool
contract skip_msb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// hydro: function skip_lsb(br: *BitReader, nbits: u32): bool
contract skip_lsb
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// hydro: function align_byte(br: *BitReader)
contract align_byte
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function writer_init(bw: *BitWriter, dst: *u8, byte_cap: usize)
contract writer_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_msb(bw: *BitWriter, val: u32, nbits: u32): bool
contract write_msb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function flush_msb(bw: *BitWriter): usize
contract flush_msb
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// hydro: function write_lsb(bw: *BitWriter, val: u32, nbits: u32): bool
contract write_lsb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function flush_lsb(bw: *BitWriter): usize
contract flush_lsb
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function writer_bytes(bw: *const BitWriter): usize
contract writer_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

reader_init:
	do
		let br @ abi.arg0, src @ abi.arg1, byte_len @ abi.arg2
		let zero @ abi.t0
		if br == 0 then
			ret
		end
		if src == 0 then
			byte_len = 0
		end
		zero = 0
		mem64[br + BitReader.src] = src
		mem64[br + BitReader.byte_len] = byte_len
		mem64[br + BitReader.byte_pos] = zero
		mem64[br + BitReader.bit_buf] = zero
		mem32[br + BitReader.bit_count] = zero
		mem32[br + BitReader.eof] = zero
		ret
	end

bits_remaining:
	do
		let br @ abi.arg0
		let blen @ abi.t0, bpos @ abi.t1, cnt @ abi.arg1
		let res @ abi.ret0
		if br == 0 then
			res = 0
			ret
		end
		blen = mem64[br + BitReader.byte_len]
		bpos = mem64[br + BitReader.byte_pos]
		cnt = mem32[br + BitReader.bit_count]
		if bpos >=u blen then
			res := cnt
			ret
		end
		blen -= bpos
		blen <<= 3
		blen += cnt
		res := blen
		ret
	end

peek_msb:
	do
		let br @ abi.arg0, nbits @ abi.arg1
		let p @ abi.s0
		let nb @ abi.arg0, bpos @ abi.arg1, src @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		buf := nbits
		buf <<= 32
		buf >>= 32
		if br == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf >u 32 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, align 16
			p := br
			nb := buf
			buf = mem64[p + BitReader.bit_buf]
			cnt = mem32[p + BitReader.bit_count]
			bpos = mem64[p + BitReader.byte_pos]
			src = mem64[p + BitReader.src]
			if src ~= 0 then
				while cnt <=u 56 do
					sh = mem64[p + BitReader.byte_len]
					if bpos >=u sh then
						break
					end
					sh = mem8[src + bpos]
					bpos += 1
					buf <<= 8
					buf |= sh
					cnt += 8
				end
				mem64[p + BitReader.byte_pos] = bpos
				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
			end

			if cnt <u nb then
				r0 = 0
				r1 = 0
			else
				sh := cnt
				sh -= nb
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shr @buf, cl
				elseif_arch aarch64
					lsr @buf, @buf, @sh
				end
				r0 := buf
				r1 = 1
			end
		end
		ret
	end

read_msb:
	do
		let br @ abi.arg0, nbits @ abi.arg1
		let p @ abi.s0
		let nb @ abi.arg0, bpos @ abi.arg1, src @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		buf := nbits
		buf <<= 32
		buf >>= 32
		if br == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf >u 32 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, align 16
			p := br
			nb := buf
			buf = mem64[p + BitReader.bit_buf]
			cnt = mem32[p + BitReader.bit_count]
			bpos = mem64[p + BitReader.byte_pos]
			src = mem64[p + BitReader.src]
			if src ~= 0 then
				while cnt <=u 56 do
					sh = mem64[p + BitReader.byte_len]
					if bpos >=u sh then
						break
					end
					sh = mem8[src + bpos]
					bpos += 1
					buf <<= 8
					buf |= sh
					cnt += 8
				end
				mem64[p + BitReader.byte_pos] = bpos
				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
			end

			if cnt <u nb then
				sh = 1
				mem32[p + BitReader.eof] = sh
				r0 = 0
				r1 = 0
			else
				sh := cnt
				sh -= nb
				src := buf
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shr @src, cl
				elseif_arch aarch64
					lsr @src, @src, @sh
				end

				cnt := sh
				if cnt == 0 then
					buf = 0
				else
					sh = 64
					sh -= cnt
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @buf, cl
						shr @buf, cl
					elseif_arch aarch64
						lsl @buf, @buf, @sh
						lsr @buf, @buf, @sh
					end
				end

				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
				r0 := src
				r1 = 1
			end
		end
		ret
	end

peek_lsb:
	do
		let br @ abi.arg0, nbits @ abi.arg1
		let p @ abi.s0, nb @ abi.s1, bpos @ abi.s2
		let blen @ abi.arg1, src @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let b @ abi.ret0
		let r0 @ abi.ret0, r1 @ abi.ret1

		buf := nbits
		buf <<= 32
		buf >>= 32
		if br == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf >u 32 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			p := br
			nb := buf
			buf = mem64[p + BitReader.bit_buf]
			cnt = mem32[p + BitReader.bit_count]
			bpos = mem64[p + BitReader.byte_pos]
			blen = mem64[p + BitReader.byte_len]
			src = mem64[p + BitReader.src]
			if src ~= 0 then
				while cnt <=u 56 do
					if bpos >=u blen then
						break
					end
					b = mem8[src + bpos]
					bpos += 1
					sh := cnt
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @b, cl
					elseif_arch aarch64
						lsl @b, @b, @sh
					end
					buf |= b
					cnt += 8
				end
				mem64[p + BitReader.byte_pos] = bpos
				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
			end

			if cnt <u nb then
				r0 = 0
				r1 = 0
			else
				sh := nb
				b = 1
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @b, cl
				elseif_arch aarch64
					lsl @b, @b, @sh
				end
				b -= 1
				buf &= b
				r0 := buf
				r1 = 1
			end
		end
		ret
	end

read_lsb:
	do
		let br @ abi.arg0, nbits @ abi.arg1
		let p @ abi.s0, nb @ abi.s1, bpos @ abi.s2
		let blen @ abi.arg1, src @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let b @ abi.ret0
		let r0 @ abi.ret0, r1 @ abi.ret1

		buf := nbits
		buf <<= 32
		buf >>= 32
		if br == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if buf >u 32 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, align 16
			p := br
			nb := buf
			buf = mem64[p + BitReader.bit_buf]
			cnt = mem32[p + BitReader.bit_count]
			bpos = mem64[p + BitReader.byte_pos]
			blen = mem64[p + BitReader.byte_len]
			src = mem64[p + BitReader.src]
			if src ~= 0 then
				while cnt <=u 56 do
					if bpos >=u blen then
						break
					end
					b = mem8[src + bpos]
					bpos += 1
					sh := cnt
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @b, cl
					elseif_arch aarch64
						lsl @b, @b, @sh
					end
					buf |= b
					cnt += 8
				end
				mem64[p + BitReader.byte_pos] = bpos
				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
			end

			if cnt <u nb then
				b = 1
				mem32[p + BitReader.eof] = b
				r0 = 0
				r1 = 0
			else
				sh := nb
				b = 1
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @b, cl
				elseif_arch aarch64
					lsl @b, @b, @sh
				end
				b -= 1
				bpos := buf
				bpos &= b
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shr @buf, cl
				elseif_arch aarch64
					lsr @buf, @buf, @sh
				end
				cnt -= nb
				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
				r0 := bpos
				r1 = 1
			end
		end
		ret
	end

skip_msb:
	do
		let br @ abi.arg0, nbits @ abi.arg1
		let p @ abi.s0
		let bpos @ abi.arg1, nb @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let tmp @ abi.ret0
		let res @ abi.ret0

		buf := nbits
		buf <<= 32
		buf >>= 32
		if br == 0 then
			res = 0
			ret
		end
		if buf == 0 then
			res = 1
			ret
		end

		frame save abi.s0, align 16
			p := br
			nb := buf
			buf = mem64[p + BitReader.bit_buf]
			cnt = mem32[p + BitReader.bit_count]
			bpos = mem64[p + BitReader.byte_pos]
			tmp = mem64[p + BitReader.byte_len]

			if bpos >=u tmp then
				tmp := cnt
			else
				tmp -= bpos
				tmp <<= 3
				tmp += cnt
			end

			if nb >u tmp then
				tmp = 1
				mem32[p + BitReader.eof] = tmp
				res = 0
			else
				while nb >u 0 do
					if nb <=u cnt then
						cnt -= nb
						if cnt == 0 then
							buf = 0
						else
							sh = 64
							sh -= cnt
							if_arch x86
								if_abi win64_x64
									mov rcx, @sh
								else
								end
								shl @buf, cl
								shr @buf, cl
							elseif_arch aarch64
								lsl @buf, @buf, @sh
								lsr @buf, @buf, @sh
							end
						end
						nb = 0
					else
						nb -= cnt
						buf = 0
						cnt = 0
						tmp := nb
						tmp >>= 3
						bpos += tmp
						nb &= 7
						if nb >u 0 then
							tmp = mem64[p + BitReader.src]
							buf = mem8[tmp + bpos]
							bpos += 1
							cnt = 8
						end
					end
				end
				mem64[p + BitReader.byte_pos] = bpos
				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
				res = 1
			end
		end
		ret
	end

skip_lsb:
	do
		let br @ abi.arg0, nbits @ abi.arg1
		let p @ abi.s0
		let bpos @ abi.arg1, nb @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let tmp @ abi.ret0
		let res @ abi.ret0

		buf := nbits
		buf <<= 32
		buf >>= 32
		if br == 0 then
			res = 0
			ret
		end
		if buf == 0 then
			res = 1
			ret
		end

		frame save abi.s0, align 16
			p := br
			nb := buf
			buf = mem64[p + BitReader.bit_buf]
			cnt = mem32[p + BitReader.bit_count]
			bpos = mem64[p + BitReader.byte_pos]
			tmp = mem64[p + BitReader.byte_len]

			if bpos >=u tmp then
				tmp := cnt
			else
				tmp -= bpos
				tmp <<= 3
				tmp += cnt
			end

			if nb >u tmp then
				tmp = 1
				mem32[p + BitReader.eof] = tmp
				res = 0
			else
				while nb >u 0 do
					if nb <=u cnt then
						cnt -= nb
						if cnt == 0 then
							buf = 0
						else
							sh := nb
							if_arch x86
								if_abi win64_x64
									mov rcx, @sh
								else
								end
								shr @buf, cl
							elseif_arch aarch64
								lsr @buf, @buf, @sh
							end
						end
						nb = 0
					else
						nb -= cnt
						buf = 0
						cnt = 0
						tmp := nb
						tmp >>= 3
						bpos += tmp
						nb &= 7
						if nb >u 0 then
							tmp = mem64[p + BitReader.src]
							buf = mem8[tmp + bpos]
							bpos += 1
							cnt = 8
						end
					end
				end
				mem64[p + BitReader.byte_pos] = bpos
				mem64[p + BitReader.bit_buf] = buf
				mem32[p + BitReader.bit_count] = cnt
				res = 1
			end
		end
		ret
	end

align_byte:
	do
		let br @ abi.arg0
		let cnt @ abi.t0, bpos @ abi.t1, whole @ abi.arg1, zero @ abi.arg2
		if br == 0 then
			ret
		end
		cnt = mem32[br + BitReader.bit_count]
		whole := cnt
		whole >>= 3
		bpos = mem64[br + BitReader.byte_pos]
		if whole <=u bpos then
			bpos -= whole
		else
			bpos = 0
		end
		zero = 0
		mem64[br + BitReader.byte_pos] = bpos
		mem64[br + BitReader.bit_buf] = zero
		mem32[br + BitReader.bit_count] = zero
		ret
	end

writer_init:
	do
		let bw @ abi.arg0, dst @ abi.arg1, byte_cap @ abi.arg2
		let zero @ abi.t0
		if bw == 0 then
			ret
		end
		if dst == 0 then
			byte_cap = 0
		end
		zero = 0
		mem64[bw + BitWriter.dst] = dst
		mem64[bw + BitWriter.byte_cap] = byte_cap
		mem64[bw + BitWriter.byte_pos] = zero
		mem64[bw + BitWriter.bit_buf] = zero
		mem32[bw + BitWriter.bit_count] = zero
		mem32[bw + BitWriter.overflow] = zero
		ret
	end

write_msb:
	do
		let bw @ abi.arg0, val_in @ abi.arg1, nb_in @ abi.arg2
		let p @ abi.s0, dst @ abi.s1, val @ abi.s2, nb @ abi.s3
		let bpos @ abi.arg1, bcap @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let tmp @ abi.ret0
		let res @ abi.ret0

		buf := val_in
		buf <<= 32
		buf >>= 32
		cnt := nb_in
		cnt <<= 32
		cnt >>= 32
		if bw == 0 then
			res = 0
			ret
		end
		if cnt == 0 then
			res = 0
			ret
		end
		if cnt >u 32 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			p := bw
			val := buf
			nb := cnt
			tmp = mem32[p + BitWriter.overflow]
			if tmp ~= 0 then
				res = 0
			else
				// Mask val to low nb bits
				sh := nb
				tmp = 1
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @tmp, cl
				elseif_arch aarch64
					lsl @tmp, @tmp, @sh
				end
				tmp -= 1
				val &= tmp

				buf = mem64[p + BitWriter.bit_buf]
				cnt = mem32[p + BitWriter.bit_count]
				bpos = mem64[p + BitWriter.byte_pos]
				bcap = mem64[p + BitWriter.byte_cap]
				dst = mem64[p + BitWriter.dst]

				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @buf, cl
				elseif_arch aarch64
					lsl @buf, @buf, @sh
				end
				buf |= val
				cnt += nb

				while cnt >=u 8 do
					if dst == 0 then
						tmp = 1
						mem32[p + BitWriter.overflow] = tmp
						break
					end
					if bpos >=u bcap then
						tmp = 1
						mem32[p + BitWriter.overflow] = tmp
						break
					end
					cnt -= 8
					sh := cnt
					tmp := buf
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shr @tmp, cl
					elseif_arch aarch64
						lsr @tmp, @tmp, @sh
					end
					mem8[dst + bpos] = tmp
					bpos += 1
				end

				tmp = mem32[p + BitWriter.overflow]
				if tmp == 0 then
					if cnt == 0 then
						buf = 0
					else
						sh := cnt
						tmp = 1
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @tmp, cl
						elseif_arch aarch64
							lsl @tmp, @tmp, @sh
						end
						tmp -= 1
						buf &= tmp
					end
					mem64[p + BitWriter.byte_pos] = bpos
					mem64[p + BitWriter.bit_buf] = buf
					mem32[p + BitWriter.bit_count] = cnt
					res = 1
				else
					res = 0
				end
			end
		end
		ret
	end

flush_msb:
	do
		let bw @ abi.arg0
		let p @ abi.s0
		let bpos @ abi.arg1, bcap @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let tmp @ abi.ret0
		let res @ abi.ret0

		if bw == 0 then
			res = 0
			ret
		end
		frame save abi.s0, align 16
			p := bw
			tmp = mem32[p + BitWriter.overflow]
			if tmp ~= 0 then
				res = 0
			else
				bpos = mem64[p + BitWriter.byte_pos]
				cnt = mem32[p + BitWriter.bit_count]
				if cnt >u 0 then
					bcap = mem64[p + BitWriter.byte_cap]
					tmp = mem64[p + BitWriter.dst]
					if tmp == 0 then
						tmp = 1
						mem32[p + BitWriter.overflow] = tmp
						res = 0
					elseif bpos >=u bcap then
						tmp = 1
						mem32[p + BitWriter.overflow] = tmp
						res = 0
					else
						bcap := tmp
						buf = mem64[p + BitWriter.bit_buf]
						sh = 8
						sh -= cnt
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @buf, cl
						elseif_arch aarch64
							lsl @buf, @buf, @sh
						end
						mem8[bcap + bpos] = buf
						bpos += 1
						tmp = 0
						mem64[p + BitWriter.byte_pos] = bpos
						mem64[p + BitWriter.bit_buf] = tmp
						mem32[p + BitWriter.bit_count] = tmp
						res := bpos
					end
				else
					res := bpos
				end
			end
		end
		ret
	end

write_lsb:
	do
		let bw @ abi.arg0, val_in @ abi.arg1, nb_in @ abi.arg2
		let p @ abi.s0, dst @ abi.s1, val @ abi.s2, nb @ abi.s3
		let bpos @ abi.arg1, bcap @ abi.arg2, sh @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let tmp @ abi.ret0
		let res @ abi.ret0

		buf := val_in
		buf <<= 32
		buf >>= 32
		cnt := nb_in
		cnt <<= 32
		cnt >>= 32
		if bw == 0 then
			res = 0
			ret
		end
		if cnt == 0 then
			res = 0
			ret
		end
		if cnt >u 32 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			p := bw
			val := buf
			nb := cnt
			tmp = mem32[p + BitWriter.overflow]
			if tmp ~= 0 then
				res = 0
			else
				sh := nb
				tmp = 1
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @tmp, cl
				elseif_arch aarch64
					lsl @tmp, @tmp, @sh
				end
				tmp -= 1
				val &= tmp

				buf = mem64[p + BitWriter.bit_buf]
				cnt = mem32[p + BitWriter.bit_count]
				bpos = mem64[p + BitWriter.byte_pos]
				bcap = mem64[p + BitWriter.byte_cap]
				dst = mem64[p + BitWriter.dst]

				sh := cnt
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @val, cl
				elseif_arch aarch64
					lsl @val, @val, @sh
				end
				buf |= val
				cnt += nb

				while cnt >=u 8 do
					if dst == 0 then
						tmp = 1
						mem32[p + BitWriter.overflow] = tmp
						break
					end
					if bpos >=u bcap then
						tmp = 1
						mem32[p + BitWriter.overflow] = tmp
						break
					end
					mem8[dst + bpos] = buf
					bpos += 1
					buf >>= 8
					cnt -= 8
				end

				tmp = mem32[p + BitWriter.overflow]
				if tmp == 0 then
					mem64[p + BitWriter.byte_pos] = bpos
					mem64[p + BitWriter.bit_buf] = buf
					mem32[p + BitWriter.bit_count] = cnt
					res = 1
				else
					res = 0
				end
			end
		end
		ret
	end

flush_lsb:
	do
		let bw @ abi.arg0
		let bcap @ abi.arg1, dst @ abi.arg2, bpos @ abi.arg3
		let buf @ abi.t0, cnt @ abi.t1
		let res @ abi.ret0

		if bw == 0 then
			res = 0
			ret
		end
		buf = mem32[bw + BitWriter.overflow]
		if buf ~= 0 then
			res = 0
			ret
		end
		bpos = mem64[bw + BitWriter.byte_pos]
		cnt = mem32[bw + BitWriter.bit_count]
		if cnt >u 0 then
			bcap = mem64[bw + BitWriter.byte_cap]
			dst = mem64[bw + BitWriter.dst]
			if dst == 0 then
				buf = 1
				mem32[bw + BitWriter.overflow] = buf
				res = 0
				ret
			end
			if bpos >=u bcap then
				buf = 1
				mem32[bw + BitWriter.overflow] = buf
				res = 0
				ret
			end
			buf = mem64[bw + BitWriter.bit_buf]
			mem8[dst + bpos] = buf
			bpos += 1
			buf = 0
			mem64[bw + BitWriter.byte_pos] = bpos
			mem64[bw + BitWriter.bit_buf] = buf
			mem32[bw + BitWriter.bit_count] = buf
		end
		res := bpos
		ret
	end

writer_bytes:
	do
		let bw @ abi.arg0
		let ov @ abi.t0
		let res @ abi.ret0
		if bw == 0 then
			res = 0
			ret
		end
		ov = mem32[bw + BitWriter.overflow]
		if ov ~= 0 then
			res = 0
			ret
		end
		res = mem64[bw + BitWriter.byte_pos]
		ret
	end

end
