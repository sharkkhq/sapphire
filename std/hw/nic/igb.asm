// std/hw/nic/igb.asm — Layer 1: Intel igb/igc (82576/I350/I210/I211 1GbE & I225/I226 2.5GbE) Registers, Descriptors & Helpers
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

PCI_VENDOR_INTEL = 0x8086

// ---- Hardware Family Classification ----
FAMILY_NONE     = 0 // advise:ignore enum-opportunity
FAMILY_IGB_1G   = 1 // 82576 / I350 / I210 / I211 (1GbE)
FAMILY_IGC_2500 = 2 // I225 / I226 (2.5GbE)

// ---- PCI Device Identifiers ----
DEV_82576_COPPER       = 0x10c9
DEV_82576_FIBER        = 0x10e6
DEV_82576_SERDES       = 0x10e7
DEV_82576_QUAD_COPPER  = 0x10e8
DEV_82576_NS           = 0x150a
DEV_82576_SERDES_QUAD  = 0x150d
DEV_82576_NS_SERDES    = 0x1518
DEV_82576_QUAD_ET2     = 0x1526

DEV_I350_MIN           = 0x1521
DEV_I350_MAX           = 0x1524

DEV_I210_COPPER        = 0x1533
DEV_I210_RANGE_MIN     = 0x1536
DEV_I210_RANGE_MAX     = 0x1539
DEV_I210_COPPER_FLASHL = 0x157b
DEV_I210_SERDES_FLASHL = 0x157c

DEV_I225_LM            = 0x15f2
DEV_I225_V             = 0x15f3
DEV_I225_IT            = 0x0d9f
DEV_I225_K             = 0x3100
DEV_I225_K2            = 0x3101
DEV_I225_LMVP          = 0x5502
DEV_I225_V2            = 0x5503
DEV_I225_BLANK_NVM     = 0x15f7
DEV_I225_I             = 0x15f8

DEV_I226_MIN           = 0x125b
DEV_I226_MAX           = 0x125f
DEV_I226_K             = 0x5504
DEV_I226_IT2           = 0x5505

// ---- MMIO Register Offsets (BAR0) ----
REG_CTRL       = 0x0000
REG_STATUS     = 0x0008
REG_EECD       = 0x0010
REG_EERD       = 0x0014
REG_CTRL_EXT   = 0x0018
REG_MDIC       = 0x0020
REG_RCTL       = 0x0100
REG_TCTL       = 0x0400
REG_TIPG       = 0x0410

REG_ICR        = 0x1500
REG_IMS        = 0x1508
REG_IMC        = 0x150c
REG_GPIE       = 0x1514
REG_EIMS       = 0x1524
REG_EIMC       = 0x1528
REG_EIAC       = 0x152c
REG_EICR       = 0x1580
REG_EITR0      = 0x1680
REG_IVAR0      = 0x1700
REG_IVAR_MISC  = 0x1740

REG_RXPBSIZE   = 0x2404
REG_TXPBSIZE   = 0x3404

REG_RXCSUM     = 0x5000
REG_RLPML      = 0x5004
REG_MTA0       = 0x5200
REG_RAL0       = 0x5400
REG_RAH0       = 0x5404
REG_MRQC       = 0x5818
REG_SWSM       = 0x5b50
REG_SW_FW_SYNC = 0x5b5c

REG_RDBAL0     = 0xc000
REG_RDBAH0     = 0xc004
REG_RDLEN0     = 0xc008
REG_SRRCTL     = 0xc00c
REG_RDH0       = 0xc010
REG_RDT0       = 0xc018
REG_RXDCTL     = 0xc028

REG_TDBAL0     = 0xe000
REG_TDBAH0     = 0xe004
REG_TDLEN0     = 0xe008
REG_TDH0       = 0xe010
REG_TDT0       = 0xe018
REG_TXDCTL     = 0xe028

// ---- Register Bitfields ----
CTRL_GIO_MASTER_DIS = 1 << 2
CTRL_SLU            = 1 << 6
CTRL_RST            = 1 << 26
CTRL_KEEP_MASK      = 0x7fffff73

STATUS_LU            = 1 << 1
STATUS_SPEED_SHIFT   = 6
STATUS_SPEED_MASK    = 0x3
STATUS_SPEED_2500    = 1 << 10
STATUS_GIO_MASTER_EN = 1 << 19

SWSM_SWESMBI   = 1 << 1
SWFW_SW_PHY_SM = 1 << 1
SWFW_FW_PHY_SM = 1 << 17
SWFW_PHY_MASK  = SWFW_SW_PHY_SM | SWFW_FW_PHY_SM

MDIC_PHYADD_1 = 1 << 21
MDIC_OP_WRITE = 1 << 26
MDIC_OP_READ  = 2 << 26
MDIC_READY    = 1 << 28
MDIC_ERROR    = 1 << 30

GPIE_MSIX_INIT    = 0xd0000010
IVAR_Q0_VEC0      = 0x00008080
EITR_INIT         = (488 << 2) | (1 << 31)
EIMS_VEC0_OTHER   = 0x80000001
IGC_RXPBSIZE_INIT = 0x00000022
IGC_TXPBSIZE_INIT = 0x00104114

SRRCTL_INIT   = 2 | (1 << 25) | (1 << 31)
RXDCTL_ENABLE = 1 << 25
RXDCTL_INIT   = RXDCTL_ENABLE | 32 | (8 << 8) | (1 << 16)
TXDCTL_ENABLE = 1 << 25
TXDCTL_INIT   = TXDCTL_ENABLE | 32 | (1 << 8) | (1 << 16)

// ---- Advanced Descriptor Flags ----
TXD_ADV_CMD_FLAGS = (3 << 20) | (1 << 24) | (1 << 25) | (1 << 27) | (1 << 29)
DESC_STAT_DD      = 1 << 0
DESC_STAT_EOP     = 1 << 1
RXD_ERR_RXE       = 0x80000000

// ---- Packed 16-Byte Advanced TX & RX Descriptors ----
struct AdvTxDesc
	buffer_addr:   u64
	cmd_type_len:  u32
	olinfo_status: u32
end
assert AdvTxDesc.SIZE == 16

struct AdvRxReadDesc
	pkt_addr: u64
	hdr_addr: u64
end
assert AdvRxReadDesc.SIZE == 16

struct AdvRxWbDesc
	rss_pkt_info: u32
	rss_hash:     u32
	status_error: u32
	length:       u16
	vlan:         u16
end
assert AdvRxWbDesc.SIZE == 16

// hydro: function classify_pci_id(dev_id: u16): u32
contract classify_pci_id
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function adv_tx_desc_fill(dst: *AdvTxDesc, addr: u64, len: u16, flags: u32)
contract adv_tx_desc_fill
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function adv_rx_wb_done(desc: *const AdvRxWbDesc): bool
contract adv_rx_wb_done
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function adv_rx_wb_len(desc: *const AdvRxWbDesc): u16
contract adv_rx_wb_len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function status_speed_mbps(status: u32, is_igc: bool): u32
contract status_speed_mbps
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

classify_pci_id:
	do
		let dev @ abi.arg0, out @ abi.ret0, t0 @ abi.t0

		dev &= 0xffff

		// 82576 family (1GbE igb)
		movi @t0, DEV_82576_COPPER
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_82576_FIBER
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_82576_SERDES
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_82576_QUAD_COPPER
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_82576_NS
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_82576_SERDES_QUAD
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_82576_NS_SERDES
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_82576_QUAD_ET2
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end

		// I350 family: 0x1521..0x1524 (1GbE igb)
		movi @t0, DEV_I350_MIN
		if dev >=u t0 then
			movi @t0, DEV_I350_MAX
			if dev <=u t0 then
				out = FAMILY_IGB_1G
				ret
			end
		end

		// I210 / I211 family (1GbE igb)
		movi @t0, DEV_I210_COPPER
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_I210_RANGE_MIN
		if dev >=u t0 then
			movi @t0, DEV_I210_RANGE_MAX
			if dev <=u t0 then
				out = FAMILY_IGB_1G
				ret
			end
		end
		movi @t0, DEV_I210_COPPER_FLASHL
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end
		movi @t0, DEV_I210_SERDES_FLASHL
		if dev == t0 then
			out = FAMILY_IGB_1G
			ret
		end

		// I225 family (2.5GbE igc)
		movi @t0, DEV_I225_LM
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_V
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_IT
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_K
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_K2
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_LMVP
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_V2
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_BLANK_NVM
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I225_I
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end

		// I226 family: 0x125B..0x125F, 0x5504, 0x5505 (2.5GbE igc)
		movi @t0, DEV_I226_MIN
		if dev >=u t0 then
			movi @t0, DEV_I226_MAX
			if dev <=u t0 then
				out = FAMILY_IGC_2500
				ret
			end
		end
		movi @t0, DEV_I226_K
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end
		movi @t0, DEV_I226_IT2
		if dev == t0 then
			out = FAMILY_IGC_2500
			ret
		end

		out = FAMILY_NONE
		ret
	end

adv_tx_desc_fill:
	do
		let dst @ abi.arg0, addr @ abi.arg1, len @ abi.arg2, fl @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if dst == 0 then
			ret
		end

		len &= 0xffff
		movi @t0, 0xffff0000
		fl &= t0
		t0 = fl
		t0 |= len

		t1 = len
		t1 <<= 14

		mem64[dst + AdvTxDesc.buffer_addr] = addr
		mem32[dst + AdvTxDesc.cmd_type_len] = t0:32
		mem32[dst + AdvTxDesc.olinfo_status] = t1:32
		ret
	end

adv_rx_wb_done:
	do
		let desc @ abi.arg0, out @ abi.ret0, t0 @ abi.t0

		if desc == 0 then
			out = 0
			ret
		end

		t0:32 = mem32[desc + AdvRxWbDesc.status_error]
		t0 &= DESC_STAT_DD
		if t0 ~= 0 then
			out = 1
			ret
		end
		out = 0
		ret
	end

adv_rx_wb_len:
	do
		let desc @ abi.arg0, out @ abi.ret0

		if desc == 0 then
			out = 0
			ret
		end

		out = mem16[desc + AdvRxWbDesc.length]
		ret
	end

status_speed_mbps:
	do
		let st @ abi.arg0, is_igc @ abi.arg1
		let out @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		movi @t0, 0xffffffff
		st &= t0
		is_igc &= 1

		t0 = st
		t0 &= STATUS_LU
		if t0 == 0 then
			out = 0
			ret
		end

		if is_igc ~= 0 then
			t0 = st
			movi @t1, STATUS_SPEED_2500
			t0 &= t1
			if t0 ~= 0 then
				movi @out, 2500
				ret
			end
		end

		t0 = st
		t0 >>= STATUS_SPEED_SHIFT
		t0 &= STATUS_SPEED_MASK
		if t0 == 0 then
			out = 10
		elseif t0 == 1 then
			out = 100
		else
			movi @out, 1000
		end
		ret
	end

end
