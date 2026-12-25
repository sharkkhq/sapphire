// kind = opcode - SH_OP_SUBGROUP_ADD: total, inclusive, exclusive for u32 then f32.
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
		if kind:32 == 5 then
			lo += 20
		else
			lo += 18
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
		movi @hi:32, 0x004e0080
		lo:32 |= hi:32
		mem32[words + 8] = lo:32
		// Parallel 16-lane inclusive scans: row_shr with zero at the boundary.
		lo:32 = temp:32
		lo:32 <<= 8
		lo:32 |= temp:32
		lo:32 <<= 9
		if kind:32 >=u 3 then
			movi @hi:32, 0x060000fa // v_add_f32_dpp
		else
			movi @hi:32, 0x4a0000fa // v_add_nc_u32_dpp
		end
		lo:32 |= hi:32
		mem32[words + 12] = lo:32
		mem32[words + 20] = lo:32
		mem32[words + 28] = lo:32
		mem32[words + 36] = lo:32
		movi @hi:32, 0xff091100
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
			if kind:32 == 3 then
				// v_add_f32_e64 dst, vcc_lo, s19
				pair:32 >>= 8
				movi @lo:32, 0xd5030000
				lo:32 |= pair:32
				mem32[words + 64] = lo:32
				movi @hi:32, 0x0200266a
				mem32[words + 68] = hi:32
				widths:32 = 0x77e
				ret
			end
			movi @lo:32, 0x806a136a
			mem32[words + 64] = lo:32
			movi @lo:32, 0x7e00026a
			kind:32 = 0x97e
		else
			if kind:32 == 5 then
				// Shift the rounded row prefixes before adding the carry. Subtracting
				// the current input would lose small prefixes and propagate its NaNs.
				lo:32 = temp:32
				lo:32 <<= 17
				movi @hi:32, 0x7e0002fa
				lo:32 |= hi:32
				mem32[words + 52] = lo:32
				hi:32 = mem32[words + 16]
				mem32[words + 56] = hi:32
				lo:32 = mem32[words + 12]
				words += 8
			end
			// Restrict EXEC to the upper row, add the carry, then restore EXEC.
			movi @hi:32, 0x877eff13
			mem32[words + 52] = hi:32
			movi @hi:32, 0xffff0000
			mem32[words + 56] = hi:32
			lo:32 -= 0x90 // VCC_LO instead of the DPP source selector
			mem32[words + 60] = lo:32
			movi @lo:32, 0xbefe0313
			mem32[words + 64] = lo:32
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
			if kind:32 == 5 then
				movi @kind:32, 0x11fe
			else
				kind:32 = 0x8fe
			end
		end
		pair:32 >>= 8
		pair:32 <<= 17
		lo:32 |= pair:32
		mem32[words + 68] = lo:32
		widths:32 = kind:32
		ret
	end
