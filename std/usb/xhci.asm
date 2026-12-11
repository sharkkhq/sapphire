// std/usb/xhci.asm — Layer 0/1: xHCI 1.2 Register Offsets, TRB/Context Structs & Helpers
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: text

module_version 1, 0, 0

// Capability Register Offsets (from MMIO base)
CAP_CAPLENGTH = 0x00
CAP_HCIVERSION = 0x02
CAP_HCSPARAMS1 = 0x04
CAP_HCSPARAMS2 = 0x08
CAP_HCSPARAMS3 = 0x0C
CAP_HCCPARAMS1 = 0x10
CAP_DBOFF = 0x14
CAP_RTSOFF = 0x18
CAP_HCCPARAMS2 = 0x1C

// HCCPARAMS1 Bitmasks (xHCI 1.2 Table 5-13)
HCCPARAMS1_AC64 = 1 << 0
HCCPARAMS1_CSZ = 1 << 2

// Operational Register Offsets (from MMIO base + CAPLENGTH)
OP_USBCMD = 0x00
OP_USBSTS = 0x04
OP_PAGESIZE = 0x08
OP_DNCTRL = 0x14
OP_CRCR = 0x18
OP_DCBAAP = 0x30
OP_CONFIG = 0x38
OP_PORTS_BASE = 0x400

// USBCMD / USBSTS Bitmasks
USBCMD_RS = 0x00000001
USBCMD_HCRST = 0x00000002
USBCMD_INTE = 0x00000004
USBCMD_HSEE = 0x00000008
USBSTS_HCH = 0x00000001
USBSTS_HSE = 0x00000004
USBSTS_EINT = 0x00000008
USBSTS_PCD = 0x00000010
USBSTS_CNR = 0x00000800

// Port Register Set Offsets (from OP_PORTS_BASE + port_idx * PORT_STRIDE)
PORT_STRIDE = 0x10
PORT_SC = 0x00
PORT_PMSC = 0x04
PORT_LI = 0x08
PORT_HLP = 0x0C

// PORTSC Bitmasks
PORTSC_CCS = 0x00000001
PORTSC_PED = 0x00000002
PORTSC_OCA = 0x00000008
PORTSC_PR = 0x00000010
PORTSC_PLS_MASK = 0x000001E0
PORTSC_PP = 0x00000200
PORTSC_SPEED_MASK = 0x00003C00
PORTSC_SPEED_SHIFT = 10
PORTSC_LWS = 0x00010000
PORTSC_CSC = 0x00020000
PORTSC_PEC = 0x00040000
PORTSC_WRC = 0x00080000
PORTSC_OCC = 0x00100000
PORTSC_PRC = 0x00200000
PORTSC_PLC = 0x00400000
PORTSC_CEC = 0x00800000
PORTSC_RW1C_MASK = 0x00FE0000
PORTSC_WPR = 0x80000000

// Runtime & Interrupter Register Offsets (from MMIO base + RTSOFF)
RT_MFINDEX = 0x00
RT_IR0 = 0x20
IR_STRIDE = 0x20
IR_IMAN = 0x00
IR_IMOD = 0x04
IR_ERSTSZ = 0x08
IR_ERSTBA = 0x10
IR_ERDP = 0x18
IMAN_IP = 0x01
IMAN_IE = 0x02
ERDP_EHB = 0x08

// Doorbell Offsets (from MMIO base + DBOFF)
DB_HOST = 0x00
DB_STRIDE = 0x04

// Extended Capability IDs
XECP_LEGACY = 1 // advise:ignore enum-opportunity
XECP_PROTOCOL = 2
XECP_EXT_PM = 3
XECP_IO_VIRT = 4
XECP_MSG_INT = 5
XECP_LOCAL_MEM = 6
XECP_DEBUG = 10

// USBLEGSUP / USBLEGCTLSTS Bitmasks (xHCI 1.2 §7.1)
USBLEGSUP_BIOS_OWNED = 1 << 16
USBLEGSUP_OS_OWNED = 1 << 24
USBLEGCTLSTS_OFF = 4
USBLEGCTLSTS_SMI_CLEAR = 0xE0000000

// Supported Protocol Extended Capability Fields (xHCI 1.2 §7.2)
XECP_PROTO_MAJOR_SHIFT = 24
XECP_PROTO_MINOR_SHIFT = 16
XECP_PROTO_PORT_OFF_MASK = 0xFF
XECP_PROTO_PORT_CNT_SHIFT = 8
XECP_PROTO_SLOT_TYPE_MASK = 0x1F

// TRB Type Constants (xHCI 1.2 Table 6-91)
TRB_NORMAL = 1 // advise:ignore enum-opportunity
TRB_SETUP = 2
TRB_DATA = 3
TRB_STATUS = 4
TRB_ISOCH = 5
TRB_LINK = 6
TRB_EVENT_DATA = 7
TRB_NOOP = 8
TRB_ENABLE_SLOT = 9
TRB_DISABLE_SLOT = 10
TRB_ADDR_DEV = 11
TRB_CONFIG_EP = 12
TRB_EVAL_CTX = 13
TRB_RESET_EP = 14
TRB_STOP_EP = 15
TRB_SET_TR_DEQ = 16
TRB_RESET_DEV = 17
TRB_NOOP_CMD = 23
TRB_TRANSFER_EVT = 32
TRB_CMD_COMP_EVT = 33
TRB_PORT_STATUS_EVT = 34
TRB_HOST_CTRL_EVT = 37
TRB_DEV_NOTIFY_EVT = 38
TRB_MFINDEX_WRAP_EVT = 39

// TRB Completion Codes (xHCI 1.2 Table 6-90)
CC_SUCCESS = 1 // advise:ignore enum-opportunity
CC_DATA_BUF_ERR = 2
CC_BABBLE = 3
CC_USB_TX_ERR = 4
CC_TRB_ERR = 5
CC_STALL = 6
CC_SHORT_PKT = 13

// Wire / DMA Structures
struct Trb
	param: u64
	status: u32
	control: u32
end
assert Trb.SIZE == 16

struct SlotCtx
	dw0: u32
	dw1: u32
	dw2: u32
	dw3: u32
	rsvd: u32[4]
end
assert SlotCtx.SIZE == 32

struct EpCtx
	dw0: u32
	dw1: u32
	tr_deq_ptr: u64
	dw4: u32
	rsvd: u32[3]
end
assert EpCtx.SIZE == 32

struct InputCtrlCtx
	drop_flags: u32
	add_flags: u32
	rsvd: u32[5]
	config_val: u8
	iface_num: u8
	alt_setting: u8
	rsvd2: u8
end
assert InputCtrlCtx.SIZE == 32

struct ErstEntry
	ring_base: u64
	ring_size: u16
	rsvd0: u16
	rsvd1: u32
end
assert ErstEntry.SIZE == 16

// hydro: function trb_type(trb: *const Trb): u8
contract trb_type
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function trb_cycle(trb: *const Trb): bool
contract trb_cycle
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function trb_cc(trb: *const Trb): u8
contract trb_cc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function trb_slot_id(trb: *const Trb): u8
contract trb_slot_id
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

trb_type:
	do
		let trb @ abi.arg0, val @ abi.arg1
		let res @ abi.ret0
		if trb == 0 then
			res = 0
			ret
		end
		val:32 = mem32[trb + Trb.control]
		val >>= 10
		val &= 0x3F
		res := val
		ret
	end

trb_cycle:
	do
		let trb @ abi.arg0, val @ abi.arg1
		let res @ abi.ret0
		if trb == 0 then
			res = 0
			ret
		end
		val:32 = mem32[trb + Trb.control]
		val &= 1
		res := val
		ret
	end

trb_cc:
	do
		let trb @ abi.arg0, val @ abi.arg1
		let res @ abi.ret0
		if trb == 0 then
			res = 0
			ret
		end
		val:32 = mem32[trb + Trb.status]
		val >>= 24
		val &= 0xFF
		res := val
		ret
	end

trb_slot_id:
	do
		let trb @ abi.arg0, val @ abi.arg1
		let res @ abi.ret0
		if trb == 0 then
			res = 0
			ret
		end
		val:32 = mem32[trb + Trb.control]
		val >>= 24
		val &= 0xFF
		res := val
		ret
	end

end
