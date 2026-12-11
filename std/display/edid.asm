// std/display/edid.asm — Layer 1: VESA EDID 1.4 / CEA-861 / DisplayID 2.0 Parser & CVT-RB Calculator
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: rodata, text

module_version 1, 0, 0

// Mode Flags (EdidMode.flags)
MODE_FLAG_INTERLACED = 0x0001
MODE_FLAG_HSYNC_POS = 0x0002
MODE_FLAG_VSYNC_POS = 0x0004
MODE_FLAG_PREFERRED = 0x0008

// Mode Source Tags (bits 4..7 of EdidMode.flags)
MODE_SRC_DTD = 0x0010
MODE_SRC_ESTABLISHED = 0x0020
MODE_SRC_STANDARD = 0x0030
MODE_SRC_CEA_VIC = 0x0040
MODE_SRC_DISPLAYID = 0x0050
MODE_SRC_CVT_RB = 0x0060
MODE_SRC_MASK = 0x00F0

// EDID Extension Block Tags
EXT_CEA_861 = 0x02
EXT_DISPLAYID = 0x70

// CEA-861.3 HDR Static Metadata EOTF Bits
HDR_EOTF_SDR = 0x01
HDR_EOTF_HDR = 0x02
HDR_EOTF_PQ = 0x04
HDR_EOTF_HLG = 0x08

struct EdidMode, layout=c
	width: u16
	height: u16
	refresh_mhz: u32
	pixel_clock_khz: u32
	h_total: u16
	v_total: u16
	h_sync_start: u16
	h_sync_end: u16
	v_sync_start: u16
	v_sync_end: u16
	flags: u32
end
assert EdidMode.SIZE == 28

struct EdidInfo, layout=c
	valid: u8
	version_major: u8
	version_minor: u8
	bpc: u8
	mfg_id: u8[4]
	product_code: u16
	width_mm: u16
	height_mm: u16
	width_cm: u8
	height_cm: u8
	serial_num: u32
	is_digital: u8
	ext_count: u8
	has_hdr_static: u8
	hdr_eotf_mask: u8
	max_cll: u8
	max_fall: u8
	colorimetry_mask: u16
	name: u8[14]
	serial_str: u8[14]
	pref_mode: EdidMode
	mode_count: u32
end
assert EdidInfo.SIZE == 88

// Internal Contracts
contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _copy_edid_str
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _append_mode
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _parse_dtd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function verify_block(block128: *const u8): bool
contract verify_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cvt_rb(width: u32, height: u32, refresh_hz: u32, out_mode: *EdidMode): bool
contract cvt_rb
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function parse(buf: *const u8, len: usize, out_info: *EdidInfo, out_modes: *EdidMode, max_modes: usize): bool
contract parse
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

region rodata, align=8

_edid_magic:
	byte 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00

	// VESA Established Timings (17 entries * 8B: width, height, hz, byte_off, bit_mask, 0)
_est_timings:
	word 720, 400
	byte 70, 0, 0x80, 0
	word 720, 400
	byte 88, 0, 0x40, 0
	word 640, 480
	byte 60, 0, 0x20, 0
	word 640, 480
	byte 67, 0, 0x10, 0
	word 640, 480
	byte 72, 0, 0x08, 0
	word 640, 480
	byte 75, 0, 0x04, 0
	word 800, 600
	byte 56, 0, 0x02, 0
	word 800, 600
	byte 60, 0, 0x01, 0
	word 800, 600
	byte 72, 1, 0x80, 0
	word 800, 600
	byte 75, 1, 0x40, 0
	word 832, 624
	byte 75, 1, 0x20, 0
	word 1024, 768
	byte 87, 1, 0x10, 0
	word 1024, 768
	byte 60, 1, 0x08, 0
	word 1024, 768
	byte 70, 1, 0x04, 0
	word 1024, 768
	byte 75, 1, 0x02, 0
	word 1280, 1024
	byte 75, 1, 0x01, 0
	word 1152, 870
	byte 75, 2, 0x80, 0
	word 0, 0
	byte 0, 0, 0, 0

	// CEA-861 Standard VIC Table (8B entries: width, height, vic, hz, 0, 0)
_cea_vic_table:
	word 640, 480
	byte 1, 60, 0, 0
	word 720, 480
	byte 2, 60, 0, 0
	word 720, 480
	byte 3, 60, 0, 0
	word 1280, 720
	byte 4, 60, 0, 0
	word 1920, 1080
	byte 16, 60, 0, 0
	word 720, 576
	byte 17, 50, 0, 0
	word 720, 576
	byte 18, 50, 0, 0
	word 1280, 720
	byte 19, 50, 0, 0
	word 1920, 1080
	byte 31, 50, 0, 0
	word 1920, 1080
	byte 32, 24, 0, 0
	word 1920, 1080
	byte 33, 25, 0, 0
	word 1920, 1080
	byte 34, 30, 0, 0
	word 1920, 1080
	byte 63, 120, 0, 0
	word 3840, 2160
	byte 93, 24, 0, 0
	word 3840, 2160
	byte 94, 25, 0, 0
	word 3840, 2160
	byte 95, 30, 0, 0
	word 3840, 2160
	byte 96, 50, 0, 0
	word 3840, 2160
	byte 97, 60, 0, 0
	word 4096, 2160
	byte 98, 24, 0, 0
	word 4096, 2160
	byte 100, 30, 0, 0
	word 4096, 2160
	byte 101, 50, 0, 0
	word 4096, 2160
	byte 102, 60, 0, 0
	word 3840, 2160
	byte 117, 100, 0, 0
	word 3840, 2160
	byte 118, 120, 0, 0
	word 0, 0
	byte 0, 0, 0, 0

	// DisplayID 2.0 Type VIII Common DMT Timing Codes (8B entries: width, height, code, hz, 0, 0)
_dmt_table:
	word 640, 480
	byte 0x04, 60, 0, 0
	word 800, 600
	byte 0x09, 60, 0, 0
	word 1024, 768
	byte 0x10, 60, 0, 0
	word 1280, 1024
	byte 0x23, 60, 0, 0
	word 1920, 1080
	byte 0x52, 60, 0, 0
	word 1280, 720
	byte 0x55, 60, 0, 0
	word 0, 0
	byte 0, 0, 0, 0

end

region text, align=16

_udiv64:
	do
		let num @ abi.arg0, den @ abi.arg1
		let res @ abi.ret0
		if den == 0 then
			res = 0
			ret
		end
		if_arch aarch64
			udiv @res, @num, @den
		elseif_arch x86_64
			mov @res, @num
			xor edx, edx
			div @den
		end
		ret
	end

_copy_edid_str:
	do
		let src @ abi.arg0, dst @ abi.arg1
		let idx @ abi.arg2, chr @ abi.arg3, end_idx @ abi.arg4
		idx = 0
		end_idx = 0
		while idx <u 13 do
			chr = mem8[src + idx]
			if chr == 0x0A then
				break
			end
			if chr == 0 then
				break
			end
			mem8[dst + idx] = chr
			if chr ~= 0x20 then
				end_idx = idx
				end_idx += 1
			end
			idx += 1
		end
		chr = 0
		mem8[dst + end_idx] = chr
		ret
	end

_append_mode:
	do
		let out_modes @ abi.arg0, max_modes @ abi.arg1, cnt_p @ abi.arg2, src @ abi.arg3
		let cnt @ abi.arg4, dst @ abi.arg5, val @ abi.t0
		if out_modes == 0 then
			ret
		end
		cnt = mem64[cnt_p]
		if cnt >=u max_modes then
			ret
		end
		// dst = out_modes + cnt * 28 (28 = 32 - 4)
		dst = cnt
		dst <<= 5
		val = cnt
		val <<= 2
		dst -= val
		dst += out_modes
		val = mem64[src + 0]
		mem64[dst + 0] = val
		val = mem64[src + 8]
		mem64[dst + 8] = val
		val = mem64[src + 16]
		mem64[dst + 16] = val
		val:32 = mem32[src + 24]
		mem32[dst + 24] = val
		cnt += 1
		mem64[cnt_p] = cnt
		ret
	end

_parse_dtd:
	do
		let desc @ abi.arg0, out_m @ abi.arg1, is_pref @ abi.arg2
		let pclk @ abi.s0, htot @ abi.s1, vtot @ abi.s2, out_s @ abi.s3, desc_s @ abi.s4
		let a @ abi.arg3, b @ abi.arg4, c @ abi.arg5, tmp @ abi.t0
		let res @ abi.ret0
		a = mem16[desc + 0]
		if a == 0 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			desc_s := desc
			out_s := out_m
			// pclk_khz = u16_le(desc) * 10
			tmp = 10
			pclk = a
			pclk *= tmp
			// h_active = d[2] | ((d[4] & 0xF0) << 4)
			a = mem8[desc_s + 2]
			tmp = mem8[desc_s + 4]
			tmp &= 0xF0
			tmp <<= 4
			a |= tmp
			// h_blank = d[3] | ((d[4] & 0x0F) << 8)
			b = mem8[desc_s + 3]
			tmp = mem8[desc_s + 4]
			tmp &= 0x0F
			tmp <<= 8
			b |= tmp
			htot = a
			htot += b
			mem16[out_s + EdidMode.width] = a
			mem16[out_s + EdidMode.h_total] = htot
			// h_sync_off = d[8] | ((d[11] & 0xC0) << 2)
			b = mem8[desc_s + 8]
			tmp = mem8[desc_s + 11]
			tmp &= 0xC0
			tmp <<= 2
			b |= tmp
			b += a
			mem16[out_s + EdidMode.h_sync_start] = b
			// h_sync_pw = d[9] | ((d[11] & 0x30) << 4)
			c = mem8[desc_s + 9]
			tmp = mem8[desc_s + 11]
			tmp &= 0x30
			tmp <<= 4
			c |= tmp
			b += c
			mem16[out_s + EdidMode.h_sync_end] = b
			// v_active = d[5] | ((d[7] & 0xF0) << 4)
			a = mem8[desc_s + 5]
			tmp = mem8[desc_s + 7]
			tmp &= 0xF0
			tmp <<= 4
			a |= tmp
			// v_blank = d[6] | ((d[7] & 0x0F) << 8)
			b = mem8[desc_s + 6]
			tmp = mem8[desc_s + 7]
			tmp &= 0x0F
			tmp <<= 8
			b |= tmp
			vtot = a
			vtot += b
			mem16[out_s + EdidMode.height] = a
			mem16[out_s + EdidMode.v_total] = vtot
			// v_sync_off = (d[10] >> 4) | ((d[11] & 0x0C) << 2)
			b = mem8[desc_s + 10]
			b >>= 4
			tmp = mem8[desc_s + 11]
			tmp &= 0x0C
			tmp <<= 2
			b |= tmp
			b += a
			mem16[out_s + EdidMode.v_sync_start] = b
			// v_sync_pw = (d[10] & 0x0F) | ((d[11] & 0x03) << 4)
			c = mem8[desc_s + 10]
			c &= 0x0F
			tmp = mem8[desc_s + 11]
			tmp &= 0x03
			tmp <<= 4
			c |= tmp
			b += c
			mem16[out_s + EdidMode.v_sync_end] = b
			// Flags from d[17]
			a = MODE_SRC_DTD
			if is_pref ~= 0 then
				a |= MODE_FLAG_PREFERRED
			end
			b = mem8[desc_s + 17]
			tmp = b
			tmp &= 0x80
			if tmp ~= 0 then
				a |= MODE_FLAG_INTERLACED
			end
			tmp = b
			tmp &= 0x18
			if tmp == 0x18 then
				tmp = b
				tmp &= 0x02
				if tmp ~= 0 then
					a |= MODE_FLAG_HSYNC_POS
				end
				tmp = b
				tmp &= 0x04
				if tmp ~= 0 then
					a |= MODE_FLAG_VSYNC_POS
				end
			end
			mem32[out_s + EdidMode.flags] = a
			mem32[out_s + EdidMode.pixel_clock_khz] = pclk
			// refresh_mhz = (pclk_khz * 1_000_000) / (h_total * v_total)
			out_m = htot
			out_m *= vtot
			if out_m == 0 then
				res = 0
				goto .dtd_done
			end
			movi @tmp, 1000000
			desc = pclk
			desc *= tmp
			invoke _udiv64
			mem32[out_s + EdidMode.refresh_mhz] = res
			res = 1
			.dtd_done:
		end
		ret
	end

verify_block:
	do
		let blk @ abi.arg0
		let idx @ abi.arg1, sum @ abi.arg2, bval @ abi.arg3
		let res @ abi.ret0
		if blk == 0 then
			res = 0
			ret
		end
		sum = 0
		idx = 0
		while idx <u 128 do
			bval = mem8[blk + idx]
			sum += bval
			idx += 1
		end
		sum &= 0xFF
		if sum == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

cvt_rb:
	do
		let width @ abi.arg0, height @ abi.arg1, hz @ abi.arg2, out_m @ abi.arg3
		let w_s @ abi.s0, h_s @ abi.s1, hz_s @ abi.s2, out_s @ abi.s3, vtot_s @ abi.s4
		let tmp @ abi.arg4, htot @ abi.arg5
		let res @ abi.ret0
		width <<= 32
		width >>= 32
		height <<= 32
		height >>= 32
		hz <<= 32
		hz >>= 32
		if out_m == 0 then
			res = 0
			ret
		end
		if width <u 64 then
			res = 0
			ret
		end
		tmp = 16384
		if width >u tmp then
			res = 0
			ret
		end
		if height <u 64 then
			res = 0
			ret
		end
		if height >u tmp then
			res = 0
			ret
		end
		if hz == 0 then
			res = 0
			ret
		end
		if hz >u 1000 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			w_s := width
			h_s := height
			hz_s := hz
			out_s := out_m
			// VESA CVT-RB v2: h_blank = 80, h_front = 8, h_sync = 32, v_min_blank = 460 us
			// frame_ns = 1_000_000_000 / hz
			movi @width, 1000000000
			height := hz_s
			invoke _udiv64
			// active_ns = frame_ns - 460_000
			movi @tmp, 460000
			if res <=u tmp then
				res = 0
				goto .cvt_done
			end
			res -= tmp
			// h_period_ns = active_ns / height
			width := res
			height := h_s
			invoke _udiv64
			if res == 0 then
				res = 0
				goto .cvt_done
			end
			// v_blank = (460_000 + h_period_ns - 1) / h_period_ns
			height := res
			movi @width, 460000
			width += height
			width -= 1
			invoke _udiv64
			if res <u 15 then
				res = 15
			end
			// v_total = height + v_blank
			vtot_s = h_s
			vtot_s += res
			htot = w_s
			htot += 80
			tmp = 65535
			if htot >u tmp then
				res = 0
				goto .cvt_done
			end
			if vtot_s >u tmp then
				res = 0
				goto .cvt_done
			end
			// Store geometry
			mem16[out_s + EdidMode.width] = w_s
			mem16[out_s + EdidMode.height] = h_s
			mem16[out_s + EdidMode.h_total] = htot
			mem16[out_s + EdidMode.v_total] = vtot_s
			tmp = w_s
			tmp += 8
			mem16[out_s + EdidMode.h_sync_start] = tmp
			tmp += 32
			mem16[out_s + EdidMode.h_sync_end] = tmp
			// v_front = v_blank - 14 (v_sync=8, v_back=6)
			tmp = vtot_s
			tmp -= 14
			mem16[out_s + EdidMode.v_sync_start] = tmp
			tmp += 8
			mem16[out_s + EdidMode.v_sync_end] = tmp
			tmp = MODE_FLAG_HSYNC_POS
			tmp |= MODE_SRC_CVT_RB
			mem32[out_s + EdidMode.flags] = tmp
			// pixel_clock_khz = (h_total * v_total * hz + 500) / 1000
			width = htot
			width *= vtot_s
			width *= hz_s
			width += 500
			height = 1000
			invoke _udiv64
			mem32[out_s + EdidMode.pixel_clock_khz] = res
			// refresh_mhz = (pixel_clock_khz * 1_000_000) / (h_total * v_total)
			movi @tmp, 1000000
			width := res
			width *= tmp
			htot = w_s
			htot += 80
			height = htot
			height *= vtot_s
			invoke _udiv64
			mem32[out_s + EdidMode.refresh_mhz] = res
			res = 1
			.cvt_done:
		end
		ret
	end

parse:
	do
		let p0 @ abi.arg0, p1 @ abi.arg1, p2 @ abi.arg2, p3 @ abi.arg3
		let p4 @ abi.arg4
		let buf_s @ abi.s0, len_s @ abi.s1, info_s @ abi.s2, idx @ abi.s3, cur @ abi.s4
		let a @ abi.arg5, b @ abi.t0, c @ abi.t1
		let res @ abi.ret0
		if p0 == 0 then
			res = 0
			ret
		end
		if p2 == 0 then
			res = 0
			ret
		end
		if p1 <u 128 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_mode: u8[32], sv_modes: u64, sv_max: u64, mode_cnt: u64, has_pref: u64, ext_end: u64, ext_pos: u64, ext_blk: u64, sv_p: u64, sv_nat: u64), align 16
			buf_s := p0
			len_s := p1
			info_s := p2
			mem64[stack + frame.sv_modes] = p3
			mem64[stack + frame.sv_max] = p4
			a = 0
			mem64[stack + frame.mode_cnt] = a
			mem64[stack + frame.has_pref] = a
			// Zero out_info (88 bytes = 11 * 8)
			idx = 0
			while idx <u 88 do
				mem64[info_s + idx] = a
				idx += 8
			end
			// Verify 8-byte EDID magic header
			addr.near @cur, _edid_magic
			a = mem64[buf_s + 0]
			b = mem64[cur + 0]
			if a ~= b then
				res = 0
				goto .parse_done
			end
			// Verify Block 0 checksum
			p0 := buf_s
			invoke verify_block
			if res == 0 then
				goto .parse_done
			end
			// Version major/minor
			a = mem8[buf_s + 18]
			mem8[info_s + EdidInfo.version_major] = a
			b = mem8[buf_s + 19]
			mem8[info_s + EdidInfo.version_minor] = b
			// 3-letter PNP Manufacturer ID (big-endian u16 at bytes 8..9)
			a = mem8[buf_s + 8]
			a <<= 8
			b = mem8[buf_s + 9]
			a |= b
			b = a
			b >>= 10
			b &= 0x1F
			b += 64
			mem8[info_s + EdidInfo.mfg_id] = b
			b = a
			b >>= 5
			b &= 0x1F
			b += 64
			mem8[info_s + EdidInfo.mfg_id + 1] = b
			b = a
			b &= 0x1F
			b += 64
			mem8[info_s + EdidInfo.mfg_id + 2] = b
			b = 0
			mem8[info_s + EdidInfo.mfg_id + 3] = b
			// Product code & serial number
			a = mem16[buf_s + 10]
			mem16[info_s + EdidInfo.product_code] = a
			a:32 = mem32[buf_s + 12]
			mem32[info_s + EdidInfo.serial_num] = a
			// Video input definition: is_digital & bpc (EDID 1.4+)
			a = mem8[buf_s + 20]
			b = a
			b >>= 7
			b &= 1
			mem8[info_s + EdidInfo.is_digital] = b
			if b ~= 0 then
				c = mem8[info_s + EdidInfo.version_minor]
				if c >=u 4 then
					b = a
					b >>= 4
					b &= 7
					match b
						when 1 then
							c = 6
						when 2 then
							c = 8
						when 3 then
							c = 10
						when 4 then
							c = 12
						when 5 then
							c = 14
						when 6 then
							c = 16
						else
							c = 0
					end
					mem8[info_s + EdidInfo.bpc] = c
				end
			end
			// Physical dimensions in cm (fallback mm = cm * 10)
			c = 10
			a = mem8[buf_s + 21]
			mem8[info_s + EdidInfo.width_cm] = a
			a *= c
			mem16[info_s + EdidInfo.width_mm] = a
			a = mem8[buf_s + 22]
			mem8[info_s + EdidInfo.height_cm] = a
			a *= c
			mem16[info_s + EdidInfo.height_mm] = a
			// Extension block count
			a = mem8[buf_s + 126]
			mem8[info_s + EdidInfo.ext_count] = a

			// ---- 1. Four 18-byte Descriptors in Block 0 (offsets 54, 72, 90, 108) ----
			idx = 54
			while idx <=u 108 do
				cur = buf_s
				cur += idx
				a = mem16[cur + 0]
				if a ~= 0 then
					// Detailed Timing Descriptor
					p0 := cur
					addr_stack @p1, frame.tmp_mode
					b = mem64[stack + frame.has_pref]
					if b == 0 then
						p2 = 1
					else
						p2 = 0
					end
					invoke _parse_dtd
					if res ~= 0 then
						b = mem64[stack + frame.has_pref]
						if b == 0 then
							// Copy preferred mode into out_info.pref_mode
							addr_stack @a, frame.tmp_mode
							b = mem64[a + 0]
							mem64[info_s + EdidInfo.pref_mode] = b
							b = mem64[a + 8]
							mem64[info_s + EdidInfo.pref_mode + 8] = b
							b = mem64[a + 16]
							mem64[info_s + EdidInfo.pref_mode + 16] = b
							b:32 = mem32[a + 24]
							mem32[info_s + EdidInfo.pref_mode + 24] = b
							b = 1
							mem64[stack + frame.has_pref] = b
							// Exact mm dimensions from first DTD if non-zero
							a = mem8[cur + 12]
							b = mem8[cur + 14]
							b &= 0xF0
							b <<= 4
							a |= b
							c = mem8[cur + 13]
							b = mem8[cur + 14]
							b &= 0x0F
							b <<= 8
							c |= b
							if a ~= 0 then
								if c ~= 0 then
									mem16[info_s + EdidInfo.width_mm] = a
									mem16[info_s + EdidInfo.height_mm] = c
								end
							end
						end
						p0 = mem64[stack + frame.sv_modes]
						p1 = mem64[stack + frame.sv_max]
						addr_stack @p2, frame.mode_cnt
						addr_stack @p3, frame.tmp_mode
						invoke _append_mode
					end
				else
					// Display Descriptor (0xFC = Monitor Name, 0xFF = Serial String)
					b = mem8[cur + 2]
					if b == 0 then
						b = mem8[cur + 3]
						if b == 0xFC then
							p0 = cur
							p0 += 5
							p1 = info_s
							p1 += EdidInfo.name
							invoke _copy_edid_str
						elseif b == 0xFF then
							p0 = cur
							p0 += 5
							p1 = info_s
							p1 += EdidInfo.serial_str
							invoke _copy_edid_str
						end
					end
				end
				idx += 18
			end

			// ---- 2. Established Timings (bytes 35..37) ----
			addr.near @cur, _est_timings
			a = mem16[cur + 0]
			while a ~= 0 do
				b = mem8[cur + 5]
				b += 35
				c = mem8[buf_s + b]
				b = mem8[cur + 6]
				c &= b
				if c ~= 0 then
					p0 := a
					p1 = mem16[cur + 2]
					p2 = mem8[cur + 4]
					addr_stack @p3, frame.tmp_mode
					invoke cvt_rb
					if res ~= 0 then
						addr_stack @a, frame.tmp_mode
						b:32 = mem32[a + EdidMode.flags]
						b &= 0x0F
						b |= MODE_SRC_ESTABLISHED
						mem32[a + EdidMode.flags] = b
						p0 = mem64[stack + frame.sv_modes]
						p1 = mem64[stack + frame.sv_max]
						addr_stack @p2, frame.mode_cnt
						addr_stack @p3, frame.tmp_mode
						invoke _append_mode
					end
				end
				cur += 8
				a = mem16[cur + 0]
			end

			// ---- 3. Standard Timings (bytes 38..53, 8 * 2B) ----
			idx = 38
			while idx <u 54 do
				a = mem8[buf_s + idx]
				cur = idx
				cur += 1
				b = mem8[buf_s + cur]
				if a ~= 0 then
					if a == 1 then
						if b == 1 then
							idx += 2
							continue
						end
					end
					// width = (a + 31) * 8
					a += 31
					a <<= 3
					// aspect ratio in bits 7..6 of b
					c = b
					c >>= 6
					c &= 3
					match c
						when 0 then
							// 16:10 -> width * 10 / 16
							p0 = 10
							p1 = a
							p1 *= p0
							p1 >>= 4
						when 1 then
							// 4:3 -> width * 3 / 4
							p0 = 3
							p1 = a
							p1 *= p0
							p1 >>= 2
						when 2 then
							// 5:4 -> width * 4 / 5
							p0 = a
							p0 <<= 2
							p1 = 5
							invoke _udiv64
							p1 := res
						else
							// 16:9 -> width * 9 / 16
							p0 = 9
							p1 = a
							p1 *= p0
							p1 >>= 4
					end
					// Recompute width (in case _udiv64 clobbered a)
					p0 = mem8[buf_s + idx]
					p0 += 31
					p0 <<= 3
					cur = idx
					cur += 1
					p2 = mem8[buf_s + cur]
					p2 &= 0x3F
					p2 += 60
					addr_stack @p3, frame.tmp_mode
					invoke cvt_rb
					if res ~= 0 then
						addr_stack @a, frame.tmp_mode
						b:32 = mem32[a + EdidMode.flags]
						b &= 0x0F
						b |= MODE_SRC_STANDARD
						mem32[a + EdidMode.flags] = b
						p0 = mem64[stack + frame.sv_modes]
						p1 = mem64[stack + frame.sv_max]
						addr_stack @p2, frame.mode_cnt
						addr_stack @p3, frame.tmp_mode
						invoke _append_mode
					end
				end
				idx += 2
			end

			// ---- 4. Extension Blocks (CEA-861 0x02 & DisplayID 2.0 0x70) ----
			a = mem8[info_s + EdidInfo.ext_count]
			b = len_s
			b -= 128
			b >>= 7
			if a >u b then
				a := b
			end
			mem64[stack + frame.ext_end] = a
			idx = 0
			while idx <u a do
				cur = idx
				cur += 1
				cur <<= 7
				cur += buf_s
				mem64[stack + frame.ext_blk] = cur
				p0 := cur
				invoke verify_block
				if res == 0 then
					idx += 1
					a = mem64[stack + frame.ext_end]
					continue
				end
				b = mem8[cur + 0]
				if b == EXT_CEA_861 then
					// CEA-861 Extension Block
					c = mem8[cur + 2]
					if c >=u 4 then
						if c <=u 127 then
							// Parse Data Block Collection [4 .. c)
							b = 4
							while b <u c do
								mem64[stack + frame.ext_pos] = b
								a = mem8[cur + b]
								p0 = a
								p0 >>= 5
								p0 &= 7
								p1 = a
								p1 &= 0x1F
								b += 1
								p2 = b
								p2 += p1
								if p2 >u c then
									break
								end
								if p0 == 2 then
									// Video Data Block (SVD / VIC list)
									mem64[stack + frame.ext_pos] = p2
									while b <u p2 do
										mem64[stack + frame.sv_p] = b
										a = mem8[cur + b]
										// Native flag is bit 7 for VIC 1..64 (codes 129..192)
										p3 = a
										p3 &= 0x7F
										c = 0
										if a >=u 129 then
											if a <=u 192 then
												c = 1
											else
												p3 := a
											end
										end
										mem64[stack + frame.sv_nat] = c
										addr.near @p4, _cea_vic_table
										p0 = mem8[p4 + 4]
										while p0 ~= 0 do
											if p0 == p3 then
												p0 = mem16[p4 + 0]
												p1 = mem16[p4 + 2]
												p2 = mem8[p4 + 5]
												addr_stack @p3, frame.tmp_mode
												invoke cvt_rb
												if res ~= 0 then
													addr_stack @a, frame.tmp_mode
													b:32 = mem32[a + EdidMode.flags]
													b &= 0x0F
													b |= MODE_SRC_CEA_VIC
													c = mem64[stack + frame.sv_nat]
													if c ~= 0 then
														b |= MODE_FLAG_PREFERRED
													end
													mem32[a + EdidMode.flags] = b
													p0 = mem64[stack + frame.sv_modes]
													p1 = mem64[stack + frame.sv_max]
													addr_stack @p2, frame.mode_cnt
													addr_stack @p3, frame.tmp_mode
													invoke _append_mode
												end
												break
											end
											p4 += 8
											p0 = mem8[p4 + 4]
										end
										b = mem64[stack + frame.sv_p]
										b += 1
										p2 = mem64[stack + frame.ext_pos]
									end
									b = mem64[stack + frame.ext_pos]
									c = mem8[cur + 2]
									continue
								elseif p0 == 7 then
									// Extended Tag Data Block
									if p1 >=u 1 then
										a = mem8[cur + b]
										if a == 0x05 then
											// Colorimetry Data Block
											if p1 >=u 3 then
												p3 = cur
												p3 += b
												p4 = mem16[p3 + 1]
												mem16[info_s + EdidInfo.colorimetry_mask] = p4
											end
										elseif a == 0x06 then
											// HDR Static Metadata Data Block
											if p1 >=u 3 then
												p3 = cur
												p3 += b
												p4 = 1
												mem8[info_s + EdidInfo.has_hdr_static] = p4
												p4 = mem8[p3 + 1]
												mem8[info_s + EdidInfo.hdr_eotf_mask] = p4
												if p1 >=u 4 then
													p4 = mem8[p3 + 3]
													mem8[info_s + EdidInfo.max_cll] = p4
												end
												if p1 >=u 5 then
													p4 = mem8[p3 + 4]
													mem8[info_s + EdidInfo.max_fall] = p4
												end
											end
										end
									end
								end
								b = p2
							end
							// Parse CEA DTDs starting at ext[2]
							b = mem8[cur + 2]
							while b <=u 109 do
								mem64[stack + frame.ext_pos] = b
								p0 = cur
								p0 += b
								a = mem16[p0 + 0]
								if a == 0 then
									break
								end
								addr_stack @p1, frame.tmp_mode
								p2 = 0
								invoke _parse_dtd
								if res ~= 0 then
									p0 = mem64[stack + frame.sv_modes]
									p1 = mem64[stack + frame.sv_max]
									addr_stack @p2, frame.mode_cnt
									addr_stack @p3, frame.tmp_mode
									invoke _append_mode
								end
								b = mem64[stack + frame.ext_pos]
								b += 18
							end
						end
					end
				elseif b == EXT_DISPLAYID then
					// DisplayID 2.0 Extension Block (0x70)
					// ext[1] = version (0x20), ext[2] = section_len, data blocks start at ext[5]
					c = mem8[cur + 2]
					if c <=u 121 then
						// Verify DisplayID internal checksum: sum(ext[1 .. 5 + c]) & 0xFF == 0
						p0 = 1
						p1 = c
						p1 += 5
						p2 = 0
						while p0 <=u p1 do
							a = mem8[cur + p0]
							p2 += a
							p0 += 1
						end
						p2 &= 0xFF
						if p2 == 0 then
							// Iterate DisplayID data blocks from offset 5 to 5 + c
							b = 5
							p1 = c
							p1 += 5
							while b <u p1 do
								p0 = p1
								p0 -= b
								if p0 <u 3 then
									break
								end
								a = cur
								a += b
								p2 = mem8[a + 0]
								p3 = mem8[a + 2]
								b += 3
								p0 = b
								p0 += p3
								if p0 >u p1 then
									break
								end
								// Save next block offset in ext_pos
								mem64[stack + frame.ext_pos] = p0
								if p2 == 0x22 then
									// Type VII Detailed Timing Data Block (20 bytes per descriptor)
									while b <u p0 do
										p4 = p0
										p4 -= b
										if p4 <u 20 then
											break
										end
										// Parse 20-byte Type VII timing descriptor at cur + b
										mem64[stack + frame.ext_blk] = b
										p4 = cur
										p4 += b
										addr_stack @a, frame.tmp_mode
										// pixel_clock_khz = (u24_le(d) + 1)
										b = mem8[p4 + 2]
										b <<= 16
										c = mem16[p4 + 0]
										b |= c
										b += 1
										mem32[a + EdidMode.pixel_clock_khz] = b
										// h_active = u16(d+4) + 1, h_blank = u16(d+6) + 1
										b = mem16[p4 + 4]
										b += 1
										c = mem16[p4 + 6]
										c += 1
										c += b
										mem16[a + EdidMode.width] = b
										mem16[a + EdidMode.h_total] = c
										// h_sync_off = (u16(d+8) & 0x7FFF) + 1, h_sync_pw = u16(d+10) + 1
										c = mem16[p4 + 8]
										c &= 0x7FFF
										c += 1
										c += b
										mem16[a + EdidMode.h_sync_start] = c
										b = mem16[p4 + 10]
										b += 1
										c += b
										mem16[a + EdidMode.h_sync_end] = c
										// v_active = u16(d+12) + 1, v_blank = u16(d+14) + 1
										b = mem16[p4 + 12]
										b += 1
										c = mem16[p4 + 14]
										c += 1
										c += b
										mem16[a + EdidMode.height] = b
										mem16[a + EdidMode.v_total] = c
										// v_sync_off = (u16(d+16) & 0x7FFF) + 1, v_sync_pw = u16(d+18) + 1
										c = mem16[p4 + 16]
										c &= 0x7FFF
										c += 1
										c += b
										mem16[a + EdidMode.v_sync_start] = c
										b = mem16[p4 + 18]
										b += 1
										c += b
										mem16[a + EdidMode.v_sync_end] = c
										// Flags
										p3 = MODE_SRC_DISPLAYID
										b = mem8[p4 + 3]
										c = b
										c &= 0x80
										if c ~= 0 then
											p3 |= MODE_FLAG_PREFERRED
										end
										c = b
										c &= 0x10
										if c ~= 0 then
											p3 |= MODE_FLAG_INTERLACED
										end
										b = mem8[p4 + 9]
										b &= 0x80
										if b ~= 0 then
											p3 |= MODE_FLAG_HSYNC_POS
										end
										b = mem8[p4 + 17]
										b &= 0x80
										if b ~= 0 then
											p3 |= MODE_FLAG_VSYNC_POS
										end
										mem32[a + EdidMode.flags] = p3
										// refresh_mhz = (pclk_khz * 1_000_000) / (h_total * v_total)
										b:32 = mem32[a + EdidMode.pixel_clock_khz]
										movi @c, 1000000
										p0 = b
										p0 *= c
										b = mem16[a + EdidMode.h_total]
										c = mem16[a + EdidMode.v_total]
										p1 = b
										p1 *= c
										invoke _udiv64
										addr_stack @a, frame.tmp_mode
										mem32[a + EdidMode.refresh_mhz] = res
										p0 = mem64[stack + frame.sv_modes]
										p1 = mem64[stack + frame.sv_max]
										addr_stack @p2, frame.mode_cnt
										addr_stack @p3, frame.tmp_mode
										invoke _append_mode
										b = mem64[stack + frame.ext_blk]
										b += 20
										p0 = mem64[stack + frame.ext_pos]
									end
								elseif p2 == 0x23 then
									// Type VIII Enumerated Timing Code Data Block (1-byte DMT codes)
									while b <u p0 do
										mem64[stack + frame.sv_p] = b
										p3 = mem8[cur + b]
										addr.near @p4, _dmt_table
										p0 = mem8[p4 + 4]
										while p0 ~= 0 do
											if p0 == p3 then
												p0 = mem16[p4 + 0]
												p1 = mem16[p4 + 2]
												p2 = mem8[p4 + 5]
												addr_stack @p3, frame.tmp_mode
												invoke cvt_rb
												if res ~= 0 then
													addr_stack @a, frame.tmp_mode
													b:32 = mem32[a + EdidMode.flags]
													b &= 0x0F
													c = MODE_SRC_DISPLAYID
													b |= c
													mem32[a + EdidMode.flags] = b
													p0 = mem64[stack + frame.sv_modes]
													p1 = mem64[stack + frame.sv_max]
													addr_stack @p2, frame.mode_cnt
													addr_stack @p3, frame.tmp_mode
													invoke _append_mode
												end
												break
											end
											p4 += 8
											p0 = mem8[p4 + 4]
										end
										b = mem64[stack + frame.sv_p]
										b += 1
										p0 = mem64[stack + frame.ext_pos]
									end
								end
								b = mem64[stack + frame.ext_pos]
								c = mem8[cur + 2]
								p1 = c
								p1 += 5
							end
						end
					end
				end
				idx += 1
				a = mem64[stack + frame.ext_end]
			end

			a = 1
			mem8[info_s + EdidInfo.valid] = a
			a = mem64[stack + frame.mode_cnt]
			mem32[info_s + EdidInfo.mode_count] = a
			res = 1
			.parse_done:
		end
		ret
	end

end
