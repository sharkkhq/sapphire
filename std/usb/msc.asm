// std/usb/msc.asm — Layer 1: USB Mass Storage Bulk-Only Transport (BOT) & SCSI Builders/Decoders
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: text

module_version 1, 0, 0

// BOT Signatures & Direction Flags (USB Mass Storage BOT 1.0 §5.1-5.2)
CBW_SIGNATURE = 0x43425355
CSW_SIGNATURE = 0x53425355
CBW_FLAG_OUT = 0x00
CBW_FLAG_IN = 0x80

// BOT CSW Status Codes (USB Mass Storage BOT 1.0 Table 5.3)
CSW_OK = 0 // advise:ignore enum-opportunity
CSW_FAILED = 1
CSW_PHASE_ERROR = 2

// SCSI Command Opcodes (SPC-4 / SBC-3)
SCSI_TEST_UNIT_READY = 0x00
SCSI_REQUEST_SENSE = 0x03
SCSI_INQUIRY = 0x12
SCSI_READ_CAPACITY10 = 0x25
SCSI_READ10 = 0x28
SCSI_WRITE10 = 0x2A

// Wire-Packed BOT & SCSI Structures
struct BotCbw
	signature: u32
	tag: u32
	data_len: u32
	flags: u8
	lun: u8
	cb_len: u8
	cb: u8[16]
end
assert BotCbw.SIZE == 31

struct BotCsw
	signature: u32
	tag: u32
	data_residue: u32
	status: u8
end
assert BotCsw.SIZE == 13

struct ScsiInquiryData
	peripheral: u8
	rmb: u8
	version: u8
	response_format: u8
	additional_len: u8
	flags: u8[3]
	vendor: u8[8]
	product: u8[16]
	revision: u8[4]
end
assert ScsiInquiryData.SIZE == 36

struct ScsiSenseData
	response_code: u8
	obsolete: u8
	sense_key: u8
	info: u8[4]
	additional_len: u8
	cmd_specific: u8[4]
	asc: u8
	ascq: u8
	fruc: u8
	key_specific: u8[3]
end
assert ScsiSenseData.SIZE == 18

struct ScsiReadCap10
	last_lba_be: u32
	block_bytes_be: u32
end
assert ScsiReadCap10.SIZE == 8

// hydro: function cbw_inquiry(dst: *BotCbw, tag: u32, lun: u8)
contract cbw_inquiry
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cbw_test_unit_ready(dst: *BotCbw, tag: u32, lun: u8)
contract cbw_test_unit_ready
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cbw_request_sense(dst: *BotCbw, tag: u32, lun: u8)
contract cbw_request_sense
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cbw_read_capacity10(dst: *BotCbw, tag: u32, lun: u8)
contract cbw_read_capacity10
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function decode_read_capacity10(buf: *const u8): (u64, u32)
contract decode_read_capacity10
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cbw_read10(dst: *BotCbw, tag: u32, lun: u8, lba: u32, block_count: u16, block_bytes: u32)
contract cbw_read10
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cbw_write10(dst: *BotCbw, tag: u32, lun: u8, lba: u32, block_count: u16, block_bytes: u32)
contract cbw_write10
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function csw_validate(buf: *const u8, expected_tag: u32): i32
contract csw_validate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

cbw_inquiry:
	do
		let dst @ abi.arg0, tag @ abi.arg1, lun @ abi.arg2
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		movi @tmp, CBW_SIGNATURE
		mem32[dst + BotCbw.signature] = tmp:32
		mem32[dst + BotCbw.tag] = tag:32
		tmp = ScsiInquiryData.SIZE
		mem32[dst + BotCbw.data_len] = tmp:32
		tmp = CBW_FLAG_IN
		mem8[dst + BotCbw.flags] = tmp
		lun &= 0x0F
		mem8[dst + BotCbw.lun] = lun
		tmp = 6
		mem8[dst + BotCbw.cb_len] = tmp
		tmp = 0
		mem64[dst + BotCbw.cb] = tmp
		mem64[dst + BotCbw.cb + 8] = tmp
		tmp = SCSI_INQUIRY
		mem8[dst + BotCbw.cb + 0] = tmp
		tmp = ScsiInquiryData.SIZE
		mem8[dst + BotCbw.cb + 4] = tmp
		ret
	end

cbw_test_unit_ready:
	do
		let dst @ abi.arg0, tag @ abi.arg1, lun @ abi.arg2
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		movi @tmp, CBW_SIGNATURE
		mem32[dst + BotCbw.signature] = tmp:32
		mem32[dst + BotCbw.tag] = tag:32
		tmp = 0
		mem32[dst + BotCbw.data_len] = tmp:32
		mem8[dst + BotCbw.flags] = tmp
		lun &= 0x0F
		mem8[dst + BotCbw.lun] = lun
		tmp = 6
		mem8[dst + BotCbw.cb_len] = tmp
		tmp = 0
		mem64[dst + BotCbw.cb] = tmp
		mem64[dst + BotCbw.cb + 8] = tmp
		ret
	end

cbw_request_sense:
	do
		let dst @ abi.arg0, tag @ abi.arg1, lun @ abi.arg2
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		movi @tmp, CBW_SIGNATURE
		mem32[dst + BotCbw.signature] = tmp:32
		mem32[dst + BotCbw.tag] = tag:32
		tmp = ScsiSenseData.SIZE
		mem32[dst + BotCbw.data_len] = tmp:32
		tmp = CBW_FLAG_IN
		mem8[dst + BotCbw.flags] = tmp
		lun &= 0x0F
		mem8[dst + BotCbw.lun] = lun
		tmp = 6
		mem8[dst + BotCbw.cb_len] = tmp
		tmp = 0
		mem64[dst + BotCbw.cb] = tmp
		mem64[dst + BotCbw.cb + 8] = tmp
		tmp = SCSI_REQUEST_SENSE
		mem8[dst + BotCbw.cb + 0] = tmp
		tmp = ScsiSenseData.SIZE
		mem8[dst + BotCbw.cb + 4] = tmp
		ret
	end

cbw_read_capacity10:
	do
		let dst @ abi.arg0, tag @ abi.arg1, lun @ abi.arg2
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		movi @tmp, CBW_SIGNATURE
		mem32[dst + BotCbw.signature] = tmp:32
		mem32[dst + BotCbw.tag] = tag:32
		tmp = ScsiReadCap10.SIZE
		mem32[dst + BotCbw.data_len] = tmp:32
		tmp = CBW_FLAG_IN
		mem8[dst + BotCbw.flags] = tmp
		lun &= 0x0F
		mem8[dst + BotCbw.lun] = lun
		tmp = 10
		mem8[dst + BotCbw.cb_len] = tmp
		tmp = 0
		mem64[dst + BotCbw.cb] = tmp
		mem64[dst + BotCbw.cb + 8] = tmp
		tmp = SCSI_READ_CAPACITY10
		mem8[dst + BotCbw.cb + 0] = tmp
		ret
	end

decode_read_capacity10:
	do
		let buf @ abi.arg0
		let oct0 @ abi.arg2, oct1 @ abi.arg3
		let blk_bytes @ abi.t0, last_lba @ abi.t1
		let out_cnt @ abi.ret0, out_bsz @ abi.ret1
		if buf == 0 then
			out_cnt = 0
			out_bsz = 0
			ret
		end
		blk_bytes = mem8[buf + 4]
		blk_bytes <<= 24
		oct0 = mem8[buf + 5]
		oct0 <<= 16
		blk_bytes |= oct0
		oct0 = mem8[buf + 6]
		oct0 <<= 8
		blk_bytes |= oct0
		oct0 = mem8[buf + 7]
		blk_bytes |= oct0
		if blk_bytes == 0 then
			out_cnt = 0
			out_bsz = 0
			ret
		end
		last_lba = mem8[buf + 0]
		last_lba <<= 24
		oct1 = mem8[buf + 1]
		oct1 <<= 16
		last_lba |= oct1
		oct1 = mem8[buf + 2]
		oct1 <<= 8
		last_lba |= oct1
		oct1 = mem8[buf + 3]
		last_lba |= oct1
		last_lba += 1
		out_cnt := last_lba
		out_bsz := blk_bytes
		ret
	end

cbw_read10:
	do
		let dst @ abi.arg0, tag @ abi.arg1, lun @ abi.arg2
		let lba @ abi.arg3, blk_cnt @ abi.arg4, blk_bytes @ abi.arg5
		let tmp @ abi.t0, total @ abi.t1
		if dst == 0 then
			ret
		end
		movi @tmp, CBW_SIGNATURE
		mem32[dst + BotCbw.signature] = tmp:32
		mem32[dst + BotCbw.tag] = tag:32
		blk_cnt &= 0xFFFF
		movi @tmp, 0xFFFFFFFF
		total := blk_bytes
		total &= tmp
		total *= blk_cnt
		mem32[dst + BotCbw.data_len] = total:32
		tmp = CBW_FLAG_IN
		mem8[dst + BotCbw.flags] = tmp
		lun &= 0x0F
		mem8[dst + BotCbw.lun] = lun
		tmp = 10
		mem8[dst + BotCbw.cb_len] = tmp
		tmp = 0
		mem64[dst + BotCbw.cb] = tmp
		mem64[dst + BotCbw.cb + 8] = tmp
		tmp = SCSI_READ10
		mem8[dst + BotCbw.cb + 0] = tmp
		tmp := lba
		tmp >>= 24
		mem8[dst + BotCbw.cb + 2] = tmp
		tmp := lba
		tmp >>= 16
		mem8[dst + BotCbw.cb + 3] = tmp
		tmp := lba
		tmp >>= 8
		mem8[dst + BotCbw.cb + 4] = tmp
		mem8[dst + BotCbw.cb + 5] = lba
		tmp := blk_cnt
		tmp >>= 8
		mem8[dst + BotCbw.cb + 7] = tmp
		mem8[dst + BotCbw.cb + 8] = blk_cnt
		ret
	end

cbw_write10:
	do
		let dst @ abi.arg0, tag @ abi.arg1, lun @ abi.arg2
		let lba @ abi.arg3, blk_cnt @ abi.arg4, blk_bytes @ abi.arg5
		let tmp @ abi.t0, total @ abi.t1
		if dst == 0 then
			ret
		end
		movi @tmp, CBW_SIGNATURE
		mem32[dst + BotCbw.signature] = tmp:32
		mem32[dst + BotCbw.tag] = tag:32
		blk_cnt &= 0xFFFF
		movi @tmp, 0xFFFFFFFF
		total := blk_bytes
		total &= tmp
		total *= blk_cnt
		mem32[dst + BotCbw.data_len] = total:32
		tmp = CBW_FLAG_OUT
		mem8[dst + BotCbw.flags] = tmp
		lun &= 0x0F
		mem8[dst + BotCbw.lun] = lun
		tmp = 10
		mem8[dst + BotCbw.cb_len] = tmp
		tmp = 0
		mem64[dst + BotCbw.cb] = tmp
		mem64[dst + BotCbw.cb + 8] = tmp
		tmp = SCSI_WRITE10
		mem8[dst + BotCbw.cb + 0] = tmp
		tmp := lba
		tmp >>= 24
		mem8[dst + BotCbw.cb + 2] = tmp
		tmp := lba
		tmp >>= 16
		mem8[dst + BotCbw.cb + 3] = tmp
		tmp := lba
		tmp >>= 8
		mem8[dst + BotCbw.cb + 4] = tmp
		mem8[dst + BotCbw.cb + 5] = lba
		tmp := blk_cnt
		tmp >>= 8
		mem8[dst + BotCbw.cb + 7] = tmp
		mem8[dst + BotCbw.cb + 8] = blk_cnt
		ret
	end

csw_validate:
	do
		let buf @ abi.arg0, exp_tag @ abi.arg1
		let sig @ abi.t0, want @ abi.t1
		let res @ abi.ret0
		if buf == 0 then
			res = -1
			ret
		end
		sig:32 = mem32[buf + BotCsw.signature]
		movi @want, CSW_SIGNATURE
		if sig:32 ~= want:32 then
			res = -1
			ret
		end
		sig:32 = mem32[buf + BotCsw.tag]
		if sig:32 ~= exp_tag:32 then
			res = -1
			ret
		end
		sig = mem8[buf + BotCsw.status]
		if sig >u CSW_PHASE_ERROR then
			res = -1
			ret
		end
		res := sig
		ret
	end

end
