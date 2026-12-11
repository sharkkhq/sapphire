// std/hw/nvme.asm — Layer 0/1: NVMe 2.0 Registers, SQE/CQE/Identify Structs & PRP List Builder
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

// ---- Controller Register Offsets ----
REG_CAP   = 0x0000
REG_VS    = 0x0008
REG_INTMS = 0x000c
REG_INTMC = 0x0010
REG_CC    = 0x0014
REG_CSTS  = 0x001c
REG_NSSR  = 0x0020
REG_AQA   = 0x0024
REG_ASQ   = 0x0028
REG_ACQ   = 0x0030
REG_DBS   = 0x1000

// ---- Controller Configuration (CC) & Status (CSTS) Bits ----
CC_EN           = 1 << 0
CC_CSS_NVM      = 0 << 4
CC_MPS_SHIFT    = 7
CC_AMS_RR       = 0 << 11
CC_SHN_NONE     = 0 << 14
CC_SHN_NORMAL   = 1 << 14
CC_SHN_ABRUPT   = 2 << 14
CC_IOSQES_SHIFT = 16
CC_IOCQES_SHIFT = 20

CSTS_RDY       = 1 << 0
CSTS_CFS       = 1 << 1
CSTS_SHST_MASK = 3 << 2
CSTS_SHST_DONE = 2 << 2

// ---- Admin Command Opcodes ----
ADMIN_DELETE_SQ    = 0x00
ADMIN_CREATE_SQ    = 0x01
ADMIN_GET_LOG_PAGE = 0x02
ADMIN_DELETE_CQ    = 0x04
ADMIN_CREATE_CQ    = 0x05
ADMIN_IDENTIFY     = 0x06
ADMIN_ABORT        = 0x08
ADMIN_SET_FEATURES = 0x09
ADMIN_GET_FEATURES = 0x0a

// ---- NVM I/O Command Opcodes ----
IO_FLUSH        = 0x00 // advise:ignore enum-opportunity
IO_WRITE        = 0x01
IO_READ         = 0x02
IO_WRITE_ZEROES = 0x08
IO_DATASET_MGMT = 0x09

// ---- Identify CNS Values ----
CNS_NAMESPACE      = 0x00 // advise:ignore enum-opportunity
CNS_CONTROLLER     = 0x01
CNS_ACTIVE_NS_LIST = 0x02

// ---- Wire-Packed NVMe Structures ----
struct Sqe
	cdw0:  u32
	nsid:  u32
	cdw2:  u32
	cdw3:  u32
	mptr:  u64
	prp1:  u64
	prp2:  u64
	cdw10: u32
	cdw11: u32
	cdw12: u32
	cdw13: u32
	cdw14: u32
	cdw15: u32
end
assert Sqe.SIZE == 64

struct Cqe
	dw0:     u32
	dw1:     u32
	sq_head: u16
	sq_id:   u16
	cid:     u16
	status:  u16
end
assert Cqe.SIZE == 16

struct IdentifyCtrlHead
	vid:   u16
	ssvid: u16
	sn:    u8[20]
	mn:    u8[40]
	fr:    u8[8]
	rab:   u8
	ieee:  u8[3]
end
assert IdentifyCtrlHead.SIZE == 76

struct IdentifyNsHead
	nsze:   u64
	ncap:   u64
	nuse:   u64
	nsfeat: u8
	nlbaf:  u8
	flbas:  u8
	mc:     u8
	dpc:    u8
	dps:    u8
	nmic:   u8
	rescap: u8
	fpi:    u8
	dlfeat: u8
	nawun:  u16
	nawupf: u16
	nacwu:  u16
	nabsn:  u16
	nabo:   u16
	nabspf: u16
	noiob:  u16
end
assert IdentifyNsHead.SIZE == 48

// hydro: function build_prp_list(sqe: *Sqe, buf_phys: u64, byte_len: u32, prp_list: *u64, prp_list_phys: u64, page_size: u32): i32
contract build_prp_list
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function cqe_phase(cqe: *const Cqe): u32
contract cqe_phase
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function cqe_status_code(cqe: *const Cqe): u32
contract cqe_status_code
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function doorbell_offset(qid: u16, is_cq: bool, dstrd: u8): u64
contract doorbell_offset
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

build_prp_list:
	do
		let sqe @ abi.arg0, buf_phys @ abi.arg1, byte_len @ abi.arg2
		let prp_list @ abi.arg3, prp_list_phys @ abi.arg4, page_size @ abi.arg5
		let mask @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let next_page @ abi.s0, rem @ abi.s1, count @ abi.s2, max_ent @ abi.s3

			byte_len:32 = byte_len:32
			page_size:32 = page_size:32
			if sqe == 0 then
				out = -1
				goto .done
			end
			if byte_len == 0 then
				out = -1
				goto .done
			end
			movi @tmp, 4096
			if page_size <u tmp then
				out = -1
				goto .done
			end
			mask = page_size
			mask -= 1
			tmp = page_size
			tmp &= mask
			if tmp ~= 0 then
				out = -1
				goto .done
			end
			tmp = buf_phys
			tmp += byte_len
			if tmp <u buf_phys then
				out = -1
				goto .done
			end

			mem64[sqe + Sqe.prp1] = buf_phys
			tmp = buf_phys
			tmp &= mask
			rem = page_size
			rem -= tmp
			if byte_len <=u rem then
				tmp = 0
				mem64[sqe + Sqe.prp2] = tmp
				out = 0
				goto .done
			end

			tmp = byte_len
			tmp -= rem
			rem = tmp

			tmp = mask
			tmp = ~tmp
			next_page = buf_phys
			next_page &= tmp
			tmp = next_page
			tmp += page_size
			if tmp <u next_page then
				out = -1
				goto .done
			end
			next_page = tmp

			if rem <=u page_size then
				mem64[sqe + Sqe.prp2] = next_page
				out = 0
				goto .done
			end

			if prp_list == 0 then
				out = -1
				goto .done
			end
			if prp_list_phys == 0 then
				out = -1
				goto .done
			end
			tmp = prp_list_phys
			tmp &= mask
			if tmp ~= 0 then
				out = -1
				goto .done
			end

			max_ent = page_size
			max_ent >>= 3
			count = 0
			while rem >u 0 do
				if count >=u max_ent then
					out = -1
					goto .done
				end
				mem64[prp_list + count * 8] = next_page
				count += 1
				if rem <=u page_size then
					rem = 0
				else
					rem -= page_size
					tmp = next_page
					tmp += page_size
					if tmp <u next_page then
						out = -1
						goto .done
					end
					next_page = tmp
				end
			end

			mem64[sqe + Sqe.prp2] = prp_list_phys
			out = count
			.done:
		end
		ret
	end

cqe_phase:
	do
		let cqe @ abi.arg0, out @ abi.ret0
		if cqe == 0 then
			out = 0
			ret
		end
		out = mem16[cqe + Cqe.status]
		out &= 1
		ret
	end

cqe_status_code:
	do
		let cqe @ abi.arg0, out @ abi.ret0
		if cqe == 0 then
			out = 0
			ret
		end
		out = mem16[cqe + Cqe.status]
		out >>= 1
		out &= 0x7ff
		ret
	end

doorbell_offset:
	do
		let qid @ abi.arg0, is_cq @ abi.arg1, dstrd @ abi.arg2
		let stride @ abi.t0, idx @ abi.t1, out @ abi.ret0

		qid &= 0xffff
		is_cq &= 1
		dstrd &= 0xf

		stride = 4
		while dstrd ~= 0 do
			stride <<= 1
			dstrd -= 1
		end
		idx = qid
		idx <<= 1
		idx += is_cq
		idx *= stride
		movi @stride, REG_DBS
		idx += stride
		out = idx
		ret
	end
end
