// std/display/dpcd.asm — Layer 0/1: DisplayPort DPCD Constants & AUX/DDC Helpers
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: text

module_version 1, 0, 0

// DPCD Register Offsets (VESA DisplayPort 1.4 / eDP 1.4b)
DPCD_REV = 0x0000 // advise:ignore prefix-stutter
MAX_LINK_RATE = 0x0001
MAX_LANE_COUNT = 0x0002
MAX_DOWNSPREAD = 0x0003
EDP_CONFIG_CAP = 0x000D
DSC_SUPPORT = 0x0060
PSR_CAP = 0x0070
LINK_BW_SET = 0x0100
LANE_COUNT_SET = 0x0101
TRAINING_PATTERN_SET = 0x0102
PSR_EN_CFG = 0x0170
LANE0_1_STATUS = 0x0202
LANE2_3_STATUS = 0x0203
LANE_ALIGN_STATUS_UPDATED = 0x0204
SINK_STATUS = 0x0205
ADJUST_REQUEST_LANE0_1 = 0x0206
SET_POWER = 0x0600
EDP_DISPLAY_CTL = 0x0720 // advise:ignore enum-opportunity
EDP_BACKLIGHT_MODE_SET = 0x0721
EDP_BACKLIGHT_BRIGHTNESS_MSB = 0x0722
EDP_BACKLIGHT_BRIGHTNESS_LSB = 0x0723
EXT_CAP_BASE = 0x2200

// Link Rate Codes (DP 1.4 / DP 2.0)
RATE_UHBR10 = 0x01
RATE_RBR = 0x06
RATE_HBR = 0x0A
RATE_HBR2 = 0x14
RATE_HBR3 = 0x1E

// AUX CH Request Commands (4-bit comm field)
AUX_I2C_WRITE = 0x0
AUX_I2C_READ = 0x1
AUX_I2C_MOT = 0x4
AUX_NATIVE_WRITE = 0x8
AUX_NATIVE_READ = 0x9

// AUX CH Reply Codes
AUX_ACK = 0x0
AUX_NACK = 0x1
AUX_DEFER = 0x2

// DDC2B / E-DDC 7-bit I2C Addresses
DDC_EDID_ADDR = 0x50
DDC_SEGMENT_ADDR = 0x30

// Lane & Interlane Status Bitmasks
LANE_CR_DONE = 0x01
LANE_EQ_DONE = 0x02
LANE_SYMBOL_LOCKED = 0x04
LANE_EQ_ALL = 0x07
INTERLANE_ALIGN_DONE = 0x01

// hydro: function aux_encode_hdr(cmd: u8, addr20: u32, len: u8, out4: *u8): usize
contract aux_encode_hdr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function link_rate_kbps(code: u8): u32
contract link_rate_kbps
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cr_done(lane_status_01: u8, lane_status_23: u8, lanes: u8): bool
contract cr_done
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function eq_done(lane_status_01: u8, lane_status_23: u8, align_status: u8, lanes: u8): bool
contract eq_done
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

aux_encode_hdr:
	do
		let cmd @ abi.arg0, addr20 @ abi.arg1, len @ abi.arg2, out4 @ abi.arg3
		let hdr_b0 @ abi.arg4, tmp @ abi.arg5
		let res @ abi.ret0
		if out4 == 0 then
			res = 0
			ret
		end
		cmd &= 0x0F
		addr20 &= 0xFFFFF
		len &= 0xFF
		if len >u 16 then
			res = 0
			ret
		end
		hdr_b0 = cmd
		hdr_b0 <<= 4
		tmp = addr20
		tmp >>= 16
		tmp &= 0x0F
		hdr_b0 |= tmp
		mem8[out4 + 0] = hdr_b0
		tmp = addr20
		tmp >>= 8
		mem8[out4 + 1] = tmp
		mem8[out4 + 2] = addr20
		if len == 0 then
			res = 3
			ret
		end
		len -= 1
		mem8[out4 + 3] = len
		res = 4
		ret
	end

link_rate_kbps:
	do
		let code @ abi.arg0
		let res @ abi.ret0
		code &= 0xFF
		match code
			when RATE_RBR then
				movi @res, 1620000
			when RATE_HBR then
				movi @res, 2700000
			when RATE_HBR2 then
				movi @res, 5400000
			when RATE_HBR3 then
				movi @res, 8100000
			when RATE_UHBR10 then
				movi @res, 10000000
			else
				res = 0
		end
		ret
	end

cr_done:
	do
		let st01 @ abi.arg0, st23 @ abi.arg1, lanes @ abi.arg2
		let tmp @ abi.arg3, mask @ abi.arg4
		let res @ abi.ret0
		st01 &= 0xFF
		st23 &= 0xFF
		lanes &= 0xFF
		match lanes
			when 1 then
				tmp = st01
				tmp &= 0x01
				if tmp == 0x01 then
					res = 1
				else
					res = 0
				end
			when 2 then
				mask = 0x11
				tmp = st01
				tmp &= mask
				if tmp == 0x11 then
					res = 1
				else
					res = 0
				end
			when 4 then
				mask = 0x11
				tmp = st01
				tmp &= mask
				if tmp == 0x11 then
					tmp = st23
					tmp &= mask
					if tmp == 0x11 then
						res = 1
					else
						res = 0
					end
				else
					res = 0
				end
			else
				res = 0
		end
		ret
	end

eq_done:
	do
		let st01 @ abi.arg0, st23 @ abi.arg1, align_st @ abi.arg2, lanes @ abi.arg3
		let tmp @ abi.arg4, mask @ abi.arg5
		let res @ abi.ret0
		st01 &= 0xFF
		st23 &= 0xFF
		align_st &= 0xFF
		lanes &= 0xFF
		tmp = align_st
		tmp &= INTERLANE_ALIGN_DONE
		if tmp == 0 then
			res = 0
			ret
		end
		match lanes
			when 1 then
				tmp = st01
				tmp &= 0x07
				if tmp == 0x07 then
					res = 1
				else
					res = 0
				end
			when 2 then
				mask = 0x77
				tmp = st01
				tmp &= mask
				if tmp == 0x77 then
					res = 1
				else
					res = 0
				end
			when 4 then
				mask = 0x77
				tmp = st01
				tmp &= mask
				if tmp == 0x77 then
					tmp = st23
					tmp &= mask
					if tmp == 0x77 then
						res = 1
					else
						res = 0
					end
				else
					res = 0
				end
			else
				res = 0
		end
		ret
	end

end
