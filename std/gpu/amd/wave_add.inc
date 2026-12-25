// kind = opcode - SH_OP_SUBGROUP_ADD: total, inclusive, exclusive for add, fadd, umin, umax, smin, smax, fmin, fmax.
// pair = (destination << 8) | source. Return zero on overflow, otherwise one
// width bit per instruction (LSB first, 1 = two dwords) followed by a stop bit.
contract encode
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

encode:
	do
		let words @ abi.arg0, pair @ abi.arg1, temp @ abi.arg2, kind @ abi.arg3
		let lo @ abi.t0, hi @ abi.t1, widths @ abi.ret0
		// Both output headers start with base, count and capacity in dwords.
		lo = mem64[words + 8]
		hi = mem64[words + 16]
		lo += 18
		if kind:32 >=u 18 then
			lo += 3 // load identity and fold NaNs before widening EXEC
			if kind:32 == 20 then
				lo += 6
			elseif kind:32 == 23 then
				lo += 6
			end
		elseif kind:32 >=u 12 then
			lo += 3 // two literal XORs replace one move
			if kind:32 == 12 then
				lo += 1 // reduction combines both rows before decoding
			elseif kind:32 == 15 then
				lo += 1
			elseif kind:32 == 14 then
				lo += 2
			elseif kind:32 == 17 then
				lo += 2
			end
		elseif kind:32 >=u 6 then
			if kind:32 <u 9 then
				lo += 1 // complement input; output complement replaces the final move
			end
		end
		if kind:32 == 5 then
			lo += 2
		elseif kind:32 == 8 then
			lo += 2
		elseif kind:32 == 11 then
			lo += 2
		end
		if lo >u hi then
			widths = 0
			ret
		end
		hi = mem64[words + 8]
		mem64[words + 8] = lo
		words = mem64[words]
		hi <<= 2
		words += hi
		// Fold each active value with the identity, including singleton NaNs.
		if kind:32 >=u 18 then
			movi @lo:32, 0xbeea03ff // s_mov_b32 vcc_lo, +/-infinity
			mem32[words] = lo:32
			if kind:32 <u 21 then
				movi @hi:32, 0x7f800000
				movi @lo:32, 0x1e00006a
			else
				movi @hi:32, 0xff800000
				movi @lo:32, 0x2000006a
			end
			mem32[words + 4] = hi:32
			hi:32 = pair:32
			hi:32 &= 255
			hi:32 <<= 9
			lo:32 |= hi:32
			hi:32 = temp:32
			hi:32 <<= 17
			lo:32 |= hi:32
			mem32[words + 8] = lo:32
			words += 12
			goto .use_temp
		end
		// Map integer extrema to unsigned max. Flip the sign bit for signed order,
		// then complement for min. Zero-filled boundaries decode to the identity.
		if kind:32 >=u 12 then
			lo:32 = pair:32
			lo:32 &= 255
			lo:32 <<= 9
			movi @hi:32, 0x3a0000ff
			lo:32 |= hi:32
			if kind:32 <u 15 then
				movi @hi:32, 0x7fffffff
			else
				movi @hi:32, 0x80000000
			end
			mem32[words + 4] = hi:32
			goto .transform
		elseif kind:32 >=u 6 then
			if kind:32 <u 9 then
				lo:32 = pair:32
				lo:32 &= 255
				movi @hi:32, 0x7e006f00
				lo:32 |= hi:32
				.transform:
				hi:32 = temp:32
				hi:32 <<= 17
				lo:32 |= hi:32
				mem32[words] = lo:32
				words += 4
				if kind:32 >=u 12 then
					words += 4
				end
				.use_temp:
				pair:32 >>= 8
				pair:32 <<= 8
				pair:32 |= temp:32
			end
		end
		// s_or_saveexec_b32 s19, -1; v_cndmask_b32 temp, 0, src, s19.
		// Only scratch is written with EXEC widened, even for in-place scans.
		movi @lo:32, 0xbe933dc1
		mem32[words] = lo:32
		movi @lo:32, 0xd5010000
		lo:32 |= temp:32
		mem32[words + 4] = lo:32
		lo:32 = pair:32
		lo:32 &= 255
		lo:32 <<= 9
		if kind:32 >=u 18 then
			movi @hi:32, 0x004e006a // inactive lanes take the identity in vcc_lo
		else
			movi @hi:32, 0x004e0080
		end
		lo:32 |= hi:32
		mem32[words + 8] = lo:32
		// Float extrema preserve the destination at row boundaries instead of folding zero.
		lo:32 = temp:32
		lo:32 <<= 8
		lo:32 |= temp:32
		lo:32 <<= 9
		if kind:32 >=u 21 then
			movi @hi:32, 0x200000fa
		elseif kind:32 >=u 18 then
			movi @hi:32, 0x1e0000fa
		elseif kind:32 >=u 6 then
			movi @hi:32, 0x280000fa // v_max_u32_dpp
		elseif kind:32 >=u 3 then
			movi @hi:32, 0x060000fa // v_add_f32_dpp
		else
			movi @hi:32, 0x4a0000fa // v_add_nc_u32_dpp
		end
		lo:32 |= hi:32
		mem32[words + 12] = lo:32
		mem32[words + 20] = lo:32
		mem32[words + 28] = lo:32
		mem32[words + 36] = lo:32
		if kind:32 >=u 18 then
			movi @hi:32, 0xff011100
		else
			movi @hi:32, 0xff091100
		end
		hi:32 |= temp:32
		mem32[words + 16] = hi:32
		hi:32 += 256
		mem32[words + 24] = hi:32
		hi:32 += 512
		mem32[words + 32] = hi:32
		hi:32 += 1024
		mem32[words + 40] = hi:32
		// v_readlane_b32 vcc_lo, temp, 15
		movi @hi:32, 0xd760006a
		mem32[words + 44] = hi:32
		movi @hi:32, 0x02011f00
		hi:32 |= temp:32
		mem32[words + 48] = hi:32
		if kind:32 == 3 then
			goto .total
		elseif kind:32 == 6 then
			goto .total
		elseif kind:32 == 9 then
			goto .total
		elseif kind:32 == 12 then
			goto .total
		elseif kind:32 == 15 then
			goto .total
		elseif kind:32 == 18 then
			goto .total
		elseif kind:32 == 21 then
			goto .total
		end
		if kind:32 == 0 then
			.total:
			// Restore EXEC. Readlane ignores it even if lane 31 was inactive.
			movi @lo:32, 0xbefe0313
			mem32[words + 52] = lo:32
			movi @lo:32, 0xd7600013
			mem32[words + 56] = lo:32
			hi:32 |= 0x2000
			mem32[words + 60] = hi:32
			if kind:32 >=u 18 then
				pair:32 >>= 8
				if kind:32 == 18 then
					movi @lo:32, 0xd50f0000
				else
					movi @lo:32, 0xd5100000
				end
				kind:32 = 0x1df9
				goto .combine_rows
			elseif kind:32 >=u 12 then
				movi @lo:32, 0xd5140000 // v_max_u32_e64 temp, vcc_lo, s19
				lo:32 |= temp:32
				mem32[words + 64] = lo:32
				movi @hi:32, 0x0200266a
				mem32[words + 68] = hi:32
				words += 4
				movi @hi:32, 0x1efd
				goto .decode_signed
			end
			if kind:32 == 6 then
				// s_max_u32 vcc_lo, vcc_lo, s19; v_not_b32 dst, vcc_lo
				movi @lo:32, 0x84ea136a
				mem32[words + 64] = lo:32
				movi @lo:32, 0x7e006e6a
				movi @kind:32, 0x12fc
				goto .write_dst
			end
			if kind:32 ~= 0 then
				pair:32 >>= 8
				if kind:32 == 3 then
					movi @lo:32, 0xd5030000 // v_add_f32_e64
				else
					movi @lo:32, 0xd5140000 // v_max_u32_e64
				end
				kind:32 = 0x77e
				.combine_rows:
				lo:32 |= pair:32
				mem32[words + 64] = lo:32
				movi @hi:32, 0x0200266a
				mem32[words + 68] = hi:32
				widths:32 = kind:32
				ret
			end
			movi @lo:32, 0x806a136a
			mem32[words + 64] = lo:32
			movi @lo:32, 0x7e00026a
			kind:32 = 0x97e
		else
			if kind:32 == 8 then
				goto .shift
			elseif kind:32 == 11 then
				goto .shift
			elseif kind:32 == 14 then
				goto .shift
			elseif kind:32 == 17 then
				goto .shift
			elseif kind:32 == 20 then
				goto .shift
			elseif kind:32 == 23 then
				goto .shift
			end
			if kind:32 == 5 then
				.shift:
				// Shift before combining the carry: extrema and rounded sums aren't invertible.
				lo:32 = temp:32
				lo:32 <<= 17
				movi @hi:32, 0x7e0002fa
				lo:32 |= hi:32
				mem32[words + 52] = lo:32
				hi:32 = mem32[words + 16]
				mem32[words + 56] = hi:32
				if kind:32 >=u 18 then
					// Seed lanes 0 and 16 before applying the carry to the upper row.
					movi @lo:32, 0xbefe03ff
					mem32[words + 60] = lo:32
					movi @lo:32, 0x10001
					mem32[words + 64] = lo:32
					lo:32 = mem32[words + 52]
					lo:32 += 5 // literal instead of DPP
					mem32[words + 68] = lo:32
					lo:32 = mem32[words - 8]
					mem32[words + 72] = lo:32
					lo:32 = mem32[words + 12]
					words += 16
				else
					lo:32 = mem32[words + 12]
				end
				words += 8
			end
			// Restrict EXEC to the upper row, combine the carry, then restore EXEC.
			movi @hi:32, 0x877eff13
			mem32[words + 52] = hi:32
			movi @hi:32, 0xffff0000
			mem32[words + 56] = hi:32
			lo:32 -= 0x90 // VCC_LO instead of the DPP source selector
			mem32[words + 60] = lo:32
			movi @lo:32, 0xbefe0313
			mem32[words + 64] = lo:32
			if kind:32 >=u 18 then
				movi @lo:32, 0x7e000300
				lo:32 |= temp:32
				if kind:32 == 20 then
					movi @kind:32, 0x11ff9
				elseif kind:32 == 23 then
					movi @kind:32, 0x11ff9
				else
					movi @kind:32, 0x23f9
				end
				goto .write_dst
			elseif kind:32 >=u 12 then
				movi @hi:32, 0x19fd
				if kind:32 == 14 then
					movi @hi:32, 0x33fd
				elseif kind:32 == 17 then
					movi @hi:32, 0x33fd
				end
				.decode_signed:
				if kind:32 <u 15 then
					movi @lo:32, 0x7fffffff
				else
					movi @lo:32, 0x80000000
				end
				mem32[words + 72] = lo:32
				kind:32 = hi:32
				lo:32 = temp:32
				lo:32 <<= 9
				movi @hi:32, 0x3a0000ff
				lo:32 |= hi:32
				goto .write_dst
			end
			if kind:32 == 2 then
				movi @lo:32, 0x4c000100
				hi:32 = pair:32
				hi:32 &= 255
				hi:32 <<= 9
				lo:32 |= hi:32
			else
				movi @lo:32, 0x7e000300
			end
			lo:32 |= temp:32
			if kind:32 == 7 then
				movi @lo:32, 0x7e006f00
				lo:32 |= temp:32
				movi @kind:32, 0x11fc
			elseif kind:32 == 8 then
				movi @lo:32, 0x7e006f00
				lo:32 |= temp:32
				movi @kind:32, 0x23fc
			elseif kind:32 == 11 then
				movi @kind:32, 0x11fe
			elseif kind:32 == 5 then
				movi @kind:32, 0x11fe
			else
				kind:32 = 0x8fe
			end
		end
		.write_dst:
		pair:32 >>= 8
		pair:32 <<= 17
		lo:32 |= pair:32
		mem32[words + 68] = lo:32
		widths:32 = kind:32
		ret
	end
