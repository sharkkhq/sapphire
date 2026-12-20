// std/hw/nic/e1000e.asm — Layer 1: Intel e1000e (82574/82583V & PCH 82577..I219) Registers, Descriptors & Helpers
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

PCI_VENDOR_INTEL = 0x8086

// ---- Hardware Family Classification ----
FAMILY_NONE  = 0 // advise:ignore enum-opportunity
FAMILY_82574 = 1 // 82574L / 82574LA / 82583V (IVAR at 0x00E4, SPI EERD, PHYADD=1)
FAMILY_PCH   = 2 // 82577 / 82579 / I217 / I218 / I219 (FEXTNVM7 at 0x00E4, PHYADD=2)

// ---- MMIO Register Offsets (BAR0) ----
REG_CTRL        = 0x0000
REG_CTRL_DUP    = 0x0004
REG_STATUS      = 0x0008
REG_EECD        = 0x0010
REG_EERD        = 0x0014
REG_CTRL_EXT    = 0x0018
REG_MDIC        = 0x0020
REG_ICR         = 0x00c0
REG_ITR         = 0x00c4
REG_ICS         = 0x00c8
REG_IMS         = 0x00d0
REG_IMC         = 0x00d8
IVAR_82574      = 0x00e4 // 82574L / 82583V ONLY (FEXTNVM7 on PCH!)
FEXTNVM7_PCH    = 0x00e4 // PCH 82577..I219 ONLY (IVAR on 82574!)
REG_RCTL        = 0x0100
REG_TCTL        = 0x0400
REG_TIPG        = 0x0410
REG_LEDCTL      = 0x0e00
REG_EXTCNF_CTRL = 0x0f00
REG_PBA         = 0x1000
REG_PBS         = 0x1008
REG_RDBAL       = 0x2800
REG_RDBAH       = 0x2804
REG_RDLEN       = 0x2808
REG_RDH         = 0x2810
REG_RDT         = 0x2818
REG_RXDCTL      = 0x2828
REG_TDBAL       = 0x3800
REG_TDBAH       = 0x3804
REG_TDLEN       = 0x3808
REG_TDH         = 0x3810
REG_TDT         = 0x3818
REG_TXDCTL      = 0x3828
REG_RXCSUM      = 0x5000
REG_RFCTL       = 0x5008
REG_MTA0        = 0x5200
REG_RAL0        = 0x5400
REG_RAH0        = 0x5404
REG_MANC        = 0x5820
REG_SWSM        = 0x5b50
REG_FWSM        = 0x5b54
REG_SW_FW_SYNC  = 0x5b5c

// ---- Register Bitfields ----
CTRL_GIO_DIS   = 1 << 2
CTRL_SLU       = 1 << 6
CTRL_RST       = 1 << 26
CTRL_KEEP_MASK = 0x7fffff73

STATUS_FD         = 1 << 0
STATUS_LU         = 1 << 1
STATUS_SPEED_1000 = 2 << 6
STATUS_ASDV_1000  = 2 << 8
STATUS_GIO_EN     = 1 << 19

EECD_PRES    = 1 << 8
EECD_AUTO_RD = 1 << 9
EERD_START   = 1 << 0
EERD_DONE    = 1 << 1

BM82574L_PHY_ID1 = 0x0141
BM82574L_PHY_ID2 = 0x0cb1

CTRL_EXT_NO_IAME  = 0xf7ffffff
CTRL_EXT_DRV_LOAD = 1 << 28
CTRL_EXT_NO_DRVL  = 0xefffffff

EXTCNF_SWFLAG    = 1 << 5
EXTCNF_NO_SWFLAG = 0xffffffdf

MDIC_REG_SHIFT = 16
MDIC_PHY_SHIFT = 21
MDIC_OP_WRITE  = 1 << 26
MDIC_OP_READ   = 2 << 26
MDIC_READY     = 1 << 28
MDIC_ERROR     = 1 << 30

ICR_TXDW         = 1 << 0
ICR_LSC          = 1 << 2
ICR_RXT0         = 1 << 7
ICR_INT_ASSERTED = 1 << 31
ITR_INIT         = 500
RXCSUM_IPOFLD    = 1 << 8
RXCSUM_TUOFLD    = 1 << 9
RXCSUM_INIT      = RXCSUM_IPOFLD | RXCSUM_TUOFLD
RFCTL_EXTEN      = 1 << 15
IVAR_INIT      = 0x00080808
IMS_PCH_MASK   = (1 << 7) | (1 << 4) | (1 << 2) | (1 << 0)
IMS_82574_MASK = (1 << 24) | (1 << 22) | (1 << 20) | (1 << 7) | (1 << 4) | (1 << 2) | (1 << 0)

RCTL_EN    = 1 << 1
RCTL_BAM   = 1 << 15
RCTL_SECRC = 1 << 26
RCTL_INIT  = RCTL_EN | RCTL_BAM | RCTL_SECRC

TCTL_EN        = 1 << 1
TCTL_PSP       = 1 << 3
TCTL_COLD_MASK = 0xffc00fff
TCTL_COLD_FD   = 0x3f << 12
TCTL_COLD_HD   = 0x1ff << 12
TCTL_INIT      = TCTL_EN | TCTL_PSP | (0x0f << 4) | TCTL_COLD_FD
TIPG_INIT      = 0x0060200a

RAH_AV     = 1 << 31
MTA_DWORDS = 128

// ---- Legacy & Extended Descriptor Flags ----
TXD_CMD_EOP    = 1 << 0
TXD_CMD_IFCS   = 1 << 1
TXD_CMD_RS     = 1 << 3
TXD_CMD_DEXT   = 1 << 5
TXD_CMD_SEND   = TXD_CMD_EOP | TXD_CMD_IFCS | TXD_CMD_RS
TXD_POPTS_IXSM = 1 << 0
TXD_POPTS_TXSM = 1 << 1
DESC_STAT_DD   = 1 << 0
DESC_STAT_EOP  = 1 << 1

// ---- Packed 16-Byte Legacy RX & TX Descriptors ----
struct LegacyRxDesc
	addr:     u64
	length:   u16
	checksum: u16
	status:   u8
	errors:   u8
	special:  u16
end
assert LegacyRxDesc.SIZE == 16

struct LegacyTxDesc
	addr:    u64
	length:  u16
	cso:     u8
	cmd:     u8
	status:  u8
	css:     u8
	special: u16
end
assert LegacyTxDesc.SIZE == 16

// hydro: function classify_pci_id(dev_id: u16): u32
contract classify_pci_id
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function is_82574_family(dev_id: u16): bool
contract is_82574_family
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function mdic_read_cmd(phy: u8, reg: u8): u32
contract mdic_read_cmd
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function mdic_write_cmd(phy: u8, reg: u8, val: u16): u32
contract mdic_write_cmd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function tx_desc_fill(dst: *LegacyTxDesc, addr: u64, len: u16, cmd: u8)
contract tx_desc_fill
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

classify_pci_id:
	do
		let dev @ abi.arg0, out @ abi.ret0, t0 @ abi.t0

		dev &= 0xffff

		// 82574L / 82574LA / 82583V (3 IDs)
		movi @t0, 0x10d3
		if dev == t0 then
			out = FAMILY_82574
			ret
		end
		movi @t0, 0x10f6
		if dev == t0 then
			out = FAMILY_82574
			ret
		end
		movi @t0, 0x150c
		if dev == t0 then
			out = FAMILY_82574
			ret
		end

		// 82577LM / 82579LM / 82579V (3 IDs)
		movi @t0, 0x10ea
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x1502
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x1503
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end

		// I217-LM / I217-V (2 IDs)
		movi @t0, 0x153a
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x153b
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end

		// I218: 0x1559, 0x155A, 0x15A0..0x15A3 (6 IDs)
		movi @t0, 0x1559
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x155a
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x15a0
		if dev >=u t0 then
			movi @t0, 0x15a3
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end

		// I219 gens 1-24: 0x156F, 0x1570, 0x15B7..0x15BE, 0x15D6..0x15D8, 0x15E3 (14 IDs)
		movi @t0, 0x156f
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x1570
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x15b7
		if dev >=u t0 then
			movi @t0, 0x15be
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end
		movi @t0, 0x15d6
		if dev >=u t0 then
			movi @t0, 0x15d8
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end
		movi @t0, 0x15e3
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end

		// I219 Comet/Ice/Tiger/Alder/Raptor/Meteor/Arrow Lake (24 IDs):
		// 0x0D4C..0x0D4F, 0x0D53, 0x0D55, 0x15F4, 0x15F5, 0x15F9..0x15FC,
		// 0x1A1C..0x1A1F, 0x0DC5..0x0DC8, 0x550A..0x550D
		movi @t0, 0x0d4c
		if dev >=u t0 then
			movi @t0, 0x0d4f
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end
		movi @t0, 0x0d53
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x0d55
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x15f4
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x15f5
		if dev == t0 then
			out = FAMILY_PCH
			ret
		end
		movi @t0, 0x15f9
		if dev >=u t0 then
			movi @t0, 0x15fc
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end
		movi @t0, 0x1a1c
		if dev >=u t0 then
			movi @t0, 0x1a1f
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end
		movi @t0, 0x0dc5
		if dev >=u t0 then
			movi @t0, 0x0dc8
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end
		movi @t0, 0x550a
		if dev >=u t0 then
			movi @t0, 0x550d
			if dev <=u t0 then
				out = FAMILY_PCH
				ret
			end
		end

		out = FAMILY_NONE
		ret
	end

is_82574_family:
	do
		let dev @ abi.arg0, out @ abi.ret0, t0 @ abi.t0

		dev &= 0xffff
		movi @t0, 0x10d3
		if dev == t0 then
			out = 1
			ret
		end
		movi @t0, 0x10f6
		if dev == t0 then
			out = 1
			ret
		end
		movi @t0, 0x150c
		if dev == t0 then
			out = 1
			ret
		end
		out = 0
		ret
	end

mdic_read_cmd:
	do
		let phy @ abi.arg0, reg @ abi.arg1
		let out @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		t0 = phy
		t0 &= 0x1f
		t0 <<= MDIC_PHY_SHIFT

		t1 = reg
		t1 &= 0x1f
		t1 <<= MDIC_REG_SHIFT

		movi @out, MDIC_OP_READ
		out |= t0
		out |= t1
		ret
	end

mdic_write_cmd:
	do
		let phy @ abi.arg0, reg @ abi.arg1, val @ abi.arg2
		let out @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		t0 = phy
		t0 &= 0x1f
		t0 <<= MDIC_PHY_SHIFT

		t1 = reg
		t1 &= 0x1f
		t1 <<= MDIC_REG_SHIFT

		val &= 0xffff
		movi @out, MDIC_OP_WRITE
		out |= t0
		out |= t1
		out |= val
		ret
	end

tx_desc_fill:
	do
		let dst @ abi.arg0, addr @ abi.arg1, len @ abi.arg2, cmd @ abi.arg3
		let zero @ abi.t0

		if dst == 0 then
			ret
		end

		len &= 0xffff
		cmd &= 0xff
		zero = 0

		mem64[dst + LegacyTxDesc.addr] = addr
		mem16[dst + LegacyTxDesc.length] = len
		mem8[dst + LegacyTxDesc.cso] = zero
		mem8[dst + LegacyTxDesc.cmd] = cmd
		mem8[dst + LegacyTxDesc.status] = zero
		mem8[dst + LegacyTxDesc.css] = zero
		mem16[dst + LegacyTxDesc.special] = zero
		ret
	end

end
