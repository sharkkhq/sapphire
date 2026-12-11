// std/hw/nic/r8169.asm — Layer 1: Realtek RTL8111/8168/8125/8126 C+ Hardware Engine (Callback-Vtable)
// Covers RTL8168 legacy (PHYAR), RTL8168g/h (GPHY_OCP), RTL8125/B/D (2.5GbE), and RTL8126A (5GbE).
// Dependencies: std/mem.asm, std/hash/crc32.asm, std/hw/mii.asm (0 bytes on import, pin-safe, --no-simd)
// Callers emitting `r8169.text` must also emit `crc32.rodata`, `crc32.text`, and `mem.text`.
// Regions: text

module_version 1, 0, 0

import "std/mem.asm" as mem
import "std/hash/crc32.asm" as crc32
import "std/hw/mii.asm" as mii

// ---- Status & Error Codes ----
STATUS_OK       = 0
ERR_AGAIN       = -11
ERR_INVAL       = -22
ERR_RANGE       = -34
ERR_UNSUPPORTED = -95
ERR_TIMED_OUT   = -110

// ---- Supported Realtek PCI IDs (Vendor 0x10EC) ----
PCI_VENDOR_REALTEK = 0x10ec

PCI_DEV_RTL8168      = 0x8168
PCI_DEV_RTL8161      = 0x8161
PCI_DEV_RTL8162      = 0x8162
PCI_DEV_RTL8169      = 0x8169
PCI_DEV_RTL8167      = 0x8167
PCI_DEV_RTL8136      = 0x8136
PCI_DEV_RTL2600      = 0x2600
PCI_DEV_RTL8125      = 0x8125
PCI_DEV_KILLER_E3000 = 0x3000
PCI_DEV_RTL8126      = 0x8126
PCI_DEV_KILLER_E5000 = 0x5000

// ---- PCI Family Classification ----
FAMILY_NONE = 0 // advise:ignore enum-opportunity
FAMILY_8168 = 1 // 100M / 1GbE RTL8111/8168/8169
FAMILY_8125 = 2 // 2.5GbE RTL8125 / Killer E3000
FAMILY_8126 = 3 // 5GbE RTL8126A / Killer E5000

// ---- Hardware Generation Classification (from TxConfig XID) ----
GEN_UNKNOWN     = 0 // advise:ignore enum-opportunity
GEN_8168_LEGACY = 1 // XID < 0x4C0: PHYAR 0x60, 16-bit IMR/ISR, TPPoll 0x38
GEN_8168_OCP    = 2 // 0x4C0 <= XID < 0x600: GPHY_OCP 0xB8, 16-bit IMR/ISR, TPPoll 0x38
GEN_8125        = 3 // XID 0x609/0x641/0x688: GPHY_OCP, 32-bit IMR0/ISR0, TPPoll 0x90, 2.5G
GEN_8126        = 4 // XID 0x649/0x64A: GPHY_OCP, 32-bit IMR0/ISR0, TPPoll 0x90, 5G

XID_MASK     = 0x0fcf
XID_SHIFT    = 20
XID_OCP_MIN  = 0x04c0
XID_8125_MIN = 0x0600
XID_8125A    = 0x0609
XID_8125B    = 0x0641
XID_8125D    = 0x0688
XID_8126A_1  = 0x0649
XID_8126A_2  = 0x064a

// ---- Realtek MMIO Register Offsets ----
REG_MAC0            = 0x0000
REG_MAC4            = 0x0004
REG_MAR0            = 0x0008
REG_MAR4            = 0x000c
REG_TNPDS_LO        = 0x0020
REG_TNPDS_HI        = 0x0024
REG_CHIP_CMD        = 0x0037
REG_TPPOLL          = 0x0038
REG_IMR0_8125       = 0x0038
REG_IMR_8168        = 0x003c
REG_ISR0_8125       = 0x003c
REG_ISR_8168        = 0x003e
REG_TX_CONFIG       = 0x0040
REG_RX_CONFIG       = 0x0044
REG_CFG9346         = 0x0050
REG_PHYAR           = 0x0060
REG_PHY_STATUS      = 0x006c
REG_TPPOLL_8125     = 0x0090
REG_GPHY_OCP        = 0x00b8
REG_RX_MAX_SIZE     = 0x00da
REG_CPLUS_CMD       = 0x00e0
REG_INTR_MITIGATE   = 0x00e2
REG_RDSAR_LO        = 0x00e4
REG_RDSAR_HI        = 0x00e8
REG_MAX_TX_PKT_SIZE = 0x00ec

// ---- ChipCmd, TPPoll, Cfg9346, TxConfig, RxConfig Bits ----
CMD_TX_ENABLE = 1 << 2
CMD_RX_ENABLE = 1 << 3
CMD_RESET     = 1 << 4

TPPOLL_NPQ_8168 = 0x40
TPPOLL_NPQ_8125 = 0x0001

CFG9346_LOCK   = 0x00
CFG9346_UNLOCK = 0xc0

TX_IFG_NORMAL      = 0x03000000
TX_MXDMA_UNLIMITED = 0x00000700
TX_CONFIG_INIT     = TX_IFG_NORMAL | TX_MXDMA_UNLIMITED

RX_APM             = 1 << 1
RX_AM              = 1 << 2
RX_AB              = 1 << 3
RX_MXDMA_UNLIMITED = 0x00000700
RX_FIFO_NONE       = 0x0000e000
RX_CONFIG_INIT     = RX_APM | RX_AM | RX_AB | RX_MXDMA_UNLIMITED | RX_FIFO_NONE

CPLUS_RX_CHKSUM    = 1 << 5
MAX_TX_PKT_8168    = 0x3b
MAX_TX_PKT_8125    = 0x3f
INTR_MITIGATE_8168 = 0x5151
INTR_MITIGATE_8125 = 0x0000

// ---- Interrupt Bits (IMR/ISR) ----
IRQ_RX_OK        = 1 << 0
IRQ_RX_ERR       = 1 << 1
IRQ_TX_OK        = 1 << 2
IRQ_TX_ERR       = 1 << 3
IRQ_RX_DU        = 1 << 4
IRQ_LINK_CHG     = 1 << 5
IRQ_RX_FOVW      = 1 << 6
IRQ_MASK_DEFAULT = IRQ_RX_OK | IRQ_RX_ERR | IRQ_TX_OK | IRQ_TX_ERR | IRQ_RX_DU | IRQ_LINK_CHG | IRQ_RX_FOVW

// ---- PHY Access & PHYstatus (0x6C) Bits ----
PHYAR_WRITE_FLAG    = 0x80000000
GPHY_OCP_WRITE_FLAG = 0x80000000
GPHY_OCP_MII_BASE   = 0xa400
GPHY_OCP_AN_10G_CTL = 0xa5d4
GPHY_ADV_2500M      = 1 << 7
GPHY_ADV_5000M      = 1 << 8

PHY_ST_FULL_DUP = 1 << 0
PHY_ST_LINK_UP  = 1 << 1
PHY_ST_10M      = 1 << 2
PHY_ST_100M     = 1 << 3
PHY_ST_1000M    = 1 << 4
PHY_ST_2500M    = 1 << 10
PHY_ST_5000M    = 1 << 12

// ---- C+ Descriptor Engine Constants ----
NRX               = 64
NTX               = 64
RING_MASK         = 63
RING_BYTES        = 1024
RING_ALIGN_MASK   = 0xff
BUF_SIZE          = 2048
BUF_POOL_BYTES    = 131072
MIN_FRAME         = 14
MAX_FRAME         = 1518
FCS_BYTES         = 4
MIN_RAW_RX_BYTES  = 18

DESC_OWN            = 1 << 31
DESC_EOR            = 1 << 30
DESC_FS             = 1 << 29
DESC_LS             = 1 << 28
DESC_FS_LS          = DESC_FS | DESC_LS
DESC_RX_RES         = 1 << 21
DESC_RX_PROTO_SHIFT = 17
DESC_RX_IPF         = 1 << 16
DESC_RX_UDPF        = 1 << 15
DESC_RX_TCPF        = 1 << 14
DESC_RX_LEN_MASK    = 0x3fff

TX_V2_IPCS  = 1 << 29
TX_V2_UDPCS = 1 << 30
TX_V2_TCPCS = 1 << 31

RX_CSUM_NONE   = 0 // advise:ignore enum-opportunity
RX_CSUM_GOOD   = 1
RX_CSUM_BAD_IP = 2
RX_CSUM_BAD_L4 = 3

DMA_RX_RING  = 0 // advise:ignore enum-opportunity
DMA_TX_RING  = 1
DMA_RX_BUF   = 2
DMA_TX_BUF   = 3
SYNC_FOR_DEV = 1
SYNC_FOR_CPU = 2

SLEEP_STEP_NS = 1000000
TX_TIMEOUT_NS = 1000000000
RESET_POLLS   = 100
PHY_POLLS     = 2000

// ---- 16-Byte Realtek C+ Descriptor ----
struct RtlDesc, layout=c
	opts1: u32
	opts2: u32
	addr:  u64
end
assert RtlDesc.SIZE == 16

// ---- Platform I/O & DMA Callback Vtable (80 bytes) ----
struct RtlOps, layout=c
	read8:    u64 // (io_ctx, reg_off) -> u8
	read16:   u64 // (io_ctx, reg_off) -> u16
	read32:   u64 // (io_ctx, reg_off) -> u32
	write8:   u64 // (io_ctx, reg_off, val8)
	write16:  u64 // (io_ctx, reg_off, val16)
	write32:  u64 // (io_ctx, reg_off, val32)
	sleep_ns: u64 // (io_ctx, delta_ns) [optional]
	clock_ns: u64 // (io_ctx) -> u64 monotonic ns [optional]
	dma_sync: u64 // (io_ctx, buf_kind, off, len, dir) [optional]
	barrier:  u64 // (io_ctx) [optional]
end
assert RtlOps.SIZE == 80

// ---- Caller-Owned Realtek Controller State (152 bytes) ----
struct RtlState, layout=c
	ops:             u64
	io_ctx:          u64
	rx_ring_va:      u64
	rx_ring_iova:    u64
	tx_ring_va:      u64
	tx_ring_iova:    u64
	rx_buf_va:       u64
	tx_buf_va:       u64
	rx_buf_iova_ptr: u64
	tx_buf_iova_ptr: u64
	xid:             u32
	gen:             u32
	rx_cur:          u32
	tx_cur:          u32
	mac:             u8[8]
	last_rx_csum:    u32
	last_rx_opts1:   u32
	rx_packets:      u64
	tx_packets:      u64
	rx_errors:       u64
	rx_csum_good:    u64
	rx_csum_errors:  u64
end
assert RtlState.SIZE == 152

// ---- Internal Vtable Helper Contracts ----
contract _op_rd8
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_rd16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_rd32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_wr8
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_wr16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_wr32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_sleep
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _op_clock
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_dma_sync
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _op_barrier
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// ---- Public Contracts ----

// hydro: function classify_pci_id(dev_id: u16): u32
contract classify_pci_id
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function classify_txconfig_xid(tx_config: u32): u32
contract classify_txconfig_xid
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function multicast_hash_bit(mac: *const u8): u32
contract multicast_hash_bit
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function set_multicast(state: *RtlState, mac_list: *const u8, count: u32)
contract set_multicast
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function phy_ocp_read(state: *RtlState, ocp_addr: u16, out_val: *u16): i32
contract phy_ocp_read
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function phy_ocp_write(state: *RtlState, ocp_addr: u16, val: u16): i32
contract phy_ocp_write
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function phy_read(state: *RtlState, mii_reg: u8, out_val: *u16): i32
contract phy_read
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function phy_write(state: *RtlState, mii_reg: u8, val: u16): i32
contract phy_write
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function mask_irqs(state: *RtlState)
contract mask_irqs
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function handle_irq(state: *RtlState): u32
contract handle_irq
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function read_link_speed(state: *RtlState): u32
contract read_link_speed
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function init(state: *RtlState): i32
contract init
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function tx_submit(state: *RtlState, frame_ptr: *const u8, frame_len: u32, csum_flags: u32): i32
contract tx_submit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function rx_poll(state: *RtlState, out_frame: *u8, out_cap: u32): i32
contract rx_poll
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function quiesce(state: *RtlState)
contract quiesce
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

region text, align=16

_op_rd8:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.read8]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_read
			else
				r0 = 0
			end
		end
		ret
	end

_op_rd16:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.read16]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_read
			else
				r0 = 0
			end
		end
		ret
	end

_op_rd32:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.read32]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_read
			else
				r0 = 0
			end
		end
		ret
	end

_op_wr8:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.write8]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_write
			end
		end
		ret
	end

_op_wr16:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.write16]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_write
			end
		end
		ret
	end

_op_wr32:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.write32]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_write
			end
		end
		ret
	end

_op_sleep:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.sleep_ns]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_sleep
			end
		end
		ret
	end

_op_clock:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.clock_ns]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_clock
			else
				r0 = 0
			end
		end
		ret
	end

_op_dma_sync:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.dma_sync]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_dma_sync
			end
		end
		ret
	end

_op_barrier:
	do
		let st @ abi.arg0, ops @ abi.t0, fn_p @ abi.t1
		frame save abi.lr, align 16
			ops = mem64[st + RtlState.ops]
			fn_p = mem64[ops + RtlOps.barrier]
			if fn_p ~= 0 then
				st = mem64[st + RtlState.io_ctx]
				invoke_ind @fn_p // advise:contract cb_barrier
			end
		end
		ret
	end

classify_pci_id:
	do
		let dev @ abi.arg0, out @ abi.ret0, t0 @ abi.t0

		dev &= 0xffff

		// 100M / 1GbE RTL8111/8168/8169
		movi @t0, PCI_DEV_RTL8168
		if dev == t0 then
			out = FAMILY_8168
			ret
		end
		movi @t0, PCI_DEV_RTL8161
		if dev == t0 then
			out = FAMILY_8168
			ret
		end
		movi @t0, PCI_DEV_RTL8162
		if dev == t0 then
			out = FAMILY_8168
			ret
		end
		movi @t0, PCI_DEV_RTL8169
		if dev == t0 then
			out = FAMILY_8168
			ret
		end
		movi @t0, PCI_DEV_RTL8167
		if dev == t0 then
			out = FAMILY_8168
			ret
		end
		movi @t0, PCI_DEV_RTL8136
		if dev == t0 then
			out = FAMILY_8168
			ret
		end
		movi @t0, PCI_DEV_RTL2600
		if dev == t0 then
			out = FAMILY_8168
			ret
		end

		// 2.5GbE RTL8125 / Killer E3000
		movi @t0, PCI_DEV_RTL8125
		if dev == t0 then
			out = FAMILY_8125
			ret
		end
		movi @t0, PCI_DEV_KILLER_E3000
		if dev == t0 then
			out = FAMILY_8125
			ret
		end

		// 5GbE RTL8126A / Killer E5000
		movi @t0, PCI_DEV_RTL8126
		if dev == t0 then
			out = FAMILY_8126
			ret
		end
		movi @t0, PCI_DEV_KILLER_E5000
		if dev == t0 then
			out = FAMILY_8126
			ret
		end

		out = FAMILY_NONE
		ret
	end

classify_txconfig_xid:
	do
		let txcfg @ abi.arg0, out @ abi.ret0, xid @ abi.t1, t0 @ abi.t0

		movi @t0, 0xffffffff
		txcfg &= t0
		if txcfg == t0 then
			out = GEN_UNKNOWN
			ret
		end

		xid = txcfg
		xid >>= XID_SHIFT
		movi @t0, XID_MASK
		xid &= t0

		movi @t0, XID_8126A_1
		if xid == t0 then
			out = GEN_8126
			ret
		end
		movi @t0, XID_8126A_2
		if xid == t0 then
			out = GEN_8126
			ret
		end
		movi @t0, XID_8125_MIN
		if xid >=u t0 then
			out = GEN_8125
			ret
		end
		movi @t0, XID_OCP_MIN
		if xid >=u t0 then
			out = GEN_8168_OCP
			ret
		end
		out = GEN_8168_LEGACY
		ret
	end

multicast_hash_bit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			a1 = 6
			invoke crc32.hash
			r0:32 = ~r0:32
			t0 := r0
			t0 &= 0x3f
			r0 = 0
			a1 = 6
			while a1 ~= 0 do
				r0 <<= 1
				t1 := t0
				t1 &= 1
				r0 |= t1
				t0 >>= 1
				a1 -= 1
			end
			.done:
		end
		ret
	end

set_multicast:
	do
		let st_s @ abi.s0, list_s @ abi.s1, cnt_s @ abi.s2, lo_s @ abi.s3, hi_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				goto .done
			end

			st_s := a0
			list_s := a1
			cnt_s := a2
			movi @t0, 0xffffffff
			cnt_s &= t0
			lo_s = 0
			hi_s = 0

			if cnt_s == t0 then
				lo_s := t0
				hi_s := t0
			elseif list_s ~= 0 then
				while cnt_s ~= 0 do
					a0 := list_s
					invoke multicast_hash_bit
					if r0 <u 32 then
						t0 = 1
						while r0 ~= 0 do
							t0 <<= 1
							r0 -= 1
						end
						lo_s |= t0
					else
						r0 -= 32
						t0 = 1
						while r0 ~= 0 do
							t0 <<= 1
							r0 -= 1
						end
						hi_s |= t0
					end
					list_s += 6
					cnt_s -= 1
				end
			end

			// Realtek PCIe NICs expect MAR0 = bswap32(hi32), MAR4 = bswap32(lo32)
			a2 = 0
			t0 := hi_s
			t0 &= 0xff
			t0 <<= 24
			a2 |= t0
			t0 := hi_s
			t0 >>= 8
			t0 &= 0xff
			t0 <<= 16
			a2 |= t0
			t0 := hi_s
			t0 >>= 16
			t0 &= 0xff
			t0 <<= 8
			a2 |= t0
			t0 := hi_s
			t0 >>= 24
			t0 &= 0xff
			a2 |= t0

			a0 := st_s
			a1 = REG_MAR0
			invoke _op_wr32

			a2 = 0
			t0 := lo_s
			t0 &= 0xff
			t0 <<= 24
			a2 |= t0
			t0 := lo_s
			t0 >>= 8
			t0 &= 0xff
			t0 <<= 16
			a2 |= t0
			t0 := lo_s
			t0 >>= 16
			t0 &= 0xff
			t0 <<= 8
			a2 |= t0
			t0 := lo_s
			t0 >>= 24
			t0 &= 0xff
			a2 |= t0

			a0 := st_s
			a1 = REG_MAR4
			invoke _op_wr32
			.done:
		end
		ret
	end

phy_ocp_read:
	do
		let st_s @ abi.s0, polls @ abi.s1, out_s @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			if a2 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			st_s := a0
			out_s := a2
			a2 := a1
			movi @t0, 0xfffe
			a2 &= t0
			a2 <<= 15
			a0 := st_s
			a1 = REG_GPHY_OCP
			invoke _op_wr32

			movi @polls, PHY_POLLS
			while polls ~= 0 do
				a0 := st_s
				a1 = REG_GPHY_OCP
				invoke _op_rd32
				movi @t0, GPHY_OCP_WRITE_FLAG
				t0 &= r0
				if t0 ~= 0 then
					r0 &= 0xffff
					mem16[out_s] = r0
					r0 = STATUS_OK
					goto .done
				end
				polls -= 1
			end
			t0 = 0
			mem16[out_s] = t0
			r0 = ERR_TIMED_OUT
			.done:
		end
		ret
	end

phy_ocp_write:
	do
		let st_s @ abi.s0, polls @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			st_s := a0
			t1 := a1
			movi @t0, 0xfffe
			t1 &= t0
			t1 <<= 15
			a2 &= 0xffff
			a2 |= t1
			movi @t0, GPHY_OCP_WRITE_FLAG
			a2 |= t0
			a0 := st_s
			a1 = REG_GPHY_OCP
			invoke _op_wr32

			movi @polls, PHY_POLLS
			while polls ~= 0 do
				a0 := st_s
				a1 = REG_GPHY_OCP
				invoke _op_rd32
				movi @t0, GPHY_OCP_WRITE_FLAG
				t0 &= r0
				if t0 == 0 then
					r0 = STATUS_OK
					goto .done
				end
				polls -= 1
			end
			r0 = ERR_TIMED_OUT
			.done:
		end
		ret
	end

phy_read:
	do
		let st_s @ abi.s0, polls @ abi.s1, out_s @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			if a2 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			st_s := a0
			out_s := a2
			t0:32 = mem32[st_s + RtlState.gen]
			if t0:32 ~= GEN_8168_LEGACY then
				a1 &= 0x1f
				a1 <<= 1
				movi @t0, GPHY_OCP_MII_BASE
				a1 += t0
				a0 := st_s
				a2 := out_s
				invoke phy_ocp_read
				goto .done
			end

			a2 := a1
			a2 &= 0x1f
			a2 <<= 16
			a0 := st_s
			a1 = REG_PHYAR
			invoke _op_wr32

			movi @polls, PHY_POLLS
			while polls ~= 0 do
				a0 := st_s
				a1 = REG_PHYAR
				invoke _op_rd32
				movi @t0, PHYAR_WRITE_FLAG
				t0 &= r0
				if t0 ~= 0 then
					r0 &= 0xffff
					mem16[out_s] = r0
					r0 = STATUS_OK
					goto .done
				end
				polls -= 1
			end
			t0 = 0
			mem16[out_s] = t0
			r0 = ERR_TIMED_OUT
			.done:
		end
		ret
	end

phy_write:
	do
		let st_s @ abi.s0, polls @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			st_s := a0
			t0:32 = mem32[st_s + RtlState.gen]
			if t0:32 ~= GEN_8168_LEGACY then
				a1 &= 0x1f
				a1 <<= 1
				movi @t0, GPHY_OCP_MII_BASE
				a1 += t0
				a0 := st_s
				invoke phy_ocp_write
				goto .done
			end

			t1 := a1
			t1 &= 0x1f
			t1 <<= 16
			a2 &= 0xffff
			a2 |= t1
			movi @t0, PHYAR_WRITE_FLAG
			a2 |= t0
			a0 := st_s
			a1 = REG_PHYAR
			invoke _op_wr32

			movi @polls, PHY_POLLS
			while polls ~= 0 do
				a0 := st_s
				a1 = REG_PHYAR
				invoke _op_rd32
				movi @t0, PHYAR_WRITE_FLAG
				t0 &= r0
				if t0 == 0 then
					r0 = STATUS_OK
					goto .done
				end
				polls -= 1
			end
			r0 = ERR_TIMED_OUT
			.done:
		end
		ret
	end

mask_irqs:
	do
		let st_s @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0

		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				goto .done
			end

			st_s := a0
			t0:32 = mem32[st_s + RtlState.gen]
			if t0:32 >=u GEN_8125 then
				a0 := st_s
				a1 = REG_IMR0_8125
				a2 = 0
				invoke _op_wr32
			elseif t0:32 ~= GEN_UNKNOWN then
				a0 := st_s
				a1 = REG_IMR_8168
				a2 = 0
				invoke _op_wr16
			else
				a0 := st_s
				a1 = REG_IMR_8168
				a2 = 0
				invoke _op_wr16
				a0 := st_s
				a1 = REG_IMR0_8125
				a2 = 0
				invoke _op_wr32
			end
			.done:
		end
		ret
	end

handle_irq:
	do
		let st_s @ abi.s0, isr_s @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = 0
				goto .done
			end

			st_s := a0
			t0:32 = mem32[st_s + RtlState.gen]
			if t0:32 >=u GEN_8125 then
				a0 := st_s
				a1 = REG_ISR0_8125
				invoke _op_rd32
				isr_s := r0
				movi @t0, 0xffffffff
				isr_s &= t0
				if isr_s ~= 0 then
					a0 := st_s
					a1 = REG_ISR0_8125
					a2 := isr_s
					invoke _op_wr32
				end
			else
				a0 := st_s
				a1 = REG_ISR_8168
				invoke _op_rd16
				isr_s := r0
				isr_s &= 0xffff
				if isr_s ~= 0 then
					a0 := st_s
					a1 = REG_ISR_8168
					a2 := isr_s
					invoke _op_wr16
				end
			end
			r0 := isr_s
			.done:
		end
		ret
	end

read_link_speed:
	do
		let st_s @ abi.s0, raw_s @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = 0
				goto .done
			end

			st_s := a0
			t0:32 = mem32[st_s + RtlState.gen]
			if t0:32 >=u GEN_8125 then
				a0 := st_s
				a1 = REG_PHY_STATUS
				invoke _op_rd32
				raw_s := r0
			else
				a0 := st_s
				a1 = REG_PHY_STATUS
				invoke _op_rd8
				raw_s := r0
				raw_s &= 0xff
			end

			t0 := raw_s
			t0 &= PHY_ST_LINK_UP
			if t0 == 0 then
				r0 = 0
				goto .done
			end

			movi @t0, PHY_ST_5000M
			t0 &= raw_s
			if t0 ~= 0 then
				movi @r0, 5000
				goto .done
			end
			movi @t0, PHY_ST_2500M
			t0 &= raw_s
			if t0 ~= 0 then
				movi @r0, 2500
				goto .done
			end
			t0 := raw_s
			t0 &= PHY_ST_1000M
			if t0 ~= 0 then
				movi @r0, 1000
				goto .done
			end
			t0 := raw_s
			t0 &= PHY_ST_100M
			if t0 ~= 0 then
				r0 = 100
				goto .done
			end
			t0 := raw_s
			t0 &= PHY_ST_10M
			if t0 ~= 0 then
				r0 = 10
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end

init:
	do
		let st_s @ abi.s0, i_s @ abi.s1, gen_s @ abi.s2, rva_s @ abi.s3, iova_p @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(phy_val: u16[4], txcfg_raw: u64), align 16
			st_s := a0
			if st_s == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			// 0. Validate ops vtable, required MMIO callbacks, ring/buffer pointers & 256B alignment
			t0 = mem64[st_s + RtlState.ops]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t1 = mem64[t0 + RtlOps.read8]
			if t1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t1 = mem64[t0 + RtlOps.read16]
			if t1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t1 = mem64[t0 + RtlOps.read32]
			if t1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t1 = mem64[t0 + RtlOps.write8]
			if t1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t1 = mem64[t0 + RtlOps.write16]
			if t1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t1 = mem64[t0 + RtlOps.write32]
			if t1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			t0 = mem64[st_s + RtlState.rx_ring_va]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[st_s + RtlState.tx_ring_va]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[st_s + RtlState.rx_buf_va]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[st_s + RtlState.tx_buf_va]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[st_s + RtlState.rx_buf_iova_ptr]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[st_s + RtlState.tx_buf_iova_ptr]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[st_s + RtlState.rx_ring_iova]
			t1 = mem64[st_s + RtlState.tx_ring_iova]
			t0 |= t1
			t0 &= RING_ALIGN_MASK
			if t0 ~= 0 then
				r0 = ERR_INVAL
				goto .done
			end

			// 1. Identify chip generation via TxConfig (0x40) XID
			a0 := st_s
			a1 = REG_TX_CONFIG
			invoke _op_rd32
			mem64[stack + frame.txcfg_raw] = r0
			a0 := r0
			invoke classify_txconfig_xid
			if r0 == GEN_UNKNOWN then
				r0 = ERR_UNSUPPORTED
				goto .done
			end
			gen_s := r0
			mem32[st_s + RtlState.gen] = r0:32
			t0 = mem64[stack + frame.txcfg_raw]
			t0 >>= XID_SHIFT
			movi @t1, XID_MASK
			t0 &= t1
			mem32[st_s + RtlState.xid] = t0:32

			// 2. Mask all IRQs, clear ISR, stop RX/TX, and perform ChipCmd soft reset
			a0 := st_s
			invoke mask_irqs
			a0 := st_s
			invoke handle_irq

			a0 := st_s
			a1 = REG_RX_CONFIG
			a2 = 0
			invoke _op_wr32

			a0 := st_s
			a1 = REG_CHIP_CMD
			a2 = 0
			invoke _op_wr8

			a0 := st_s
			a1 = REG_CHIP_CMD
			a2 = CMD_RESET
			invoke _op_wr8

			i_s = RESET_POLLS
			while i_s ~= 0 do
				a0 := st_s
				a1 = REG_CHIP_CMD
				invoke _op_rd8
				r0 &= CMD_RESET
				if r0 == 0 then
					break
				end
				a0 := st_s
				movi @a1, SLEEP_STEP_NS
				invoke _op_sleep
				i_s -= 1
			end
			if i_s == 0 then
				r0 = ERR_TIMED_OUT
				goto .done
			end

			a0 := st_s
			invoke mask_irqs
			a0 := st_s
			invoke handle_irq

			// 3. Read 6-byte hardware MAC from MAC0 (0x00) & MAC4 (0x04)
			a0 := st_s
			a1 = REG_MAC0
			invoke _op_rd32
			mem32[st_s + RtlState.mac] = r0:32
			a0 := st_s
			a1 = REG_MAC4
			invoke _op_rd16
			mem16[st_s + RtlState.mac + 4] = r0
			t0 = 0
			mem16[st_s + RtlState.mac + 6] = t0

			// 4. Initialize 64 RX descriptors (OWN | (EOR if 63) | 2048) & 64 TX descriptors
			a0 := st_s
			a1 = DMA_RX_BUF
			a2 = 0
			movi @a3, BUF_POOL_BYTES
			a4 = SYNC_FOR_CPU
			invoke _op_dma_sync

			rva_s = mem64[st_s + RtlState.rx_ring_va]
			iova_p = mem64[st_s + RtlState.rx_buf_iova_ptr]
			i_s = 0
			while i_s <u NRX do
				t0 := i_s
				t0 <<= 4
				t0 += rva_s
				t1 = mem64[iova_p + i_s * 8]
				mem64[t0 + RtlDesc.addr] = t1
				a0 = 0
				mem32[t0 + RtlDesc.opts2] = a0:32
				movi @a1, DESC_OWN | BUF_SIZE
				if i_s == RING_MASK then
					movi @a2, DESC_EOR
					a1 |= a2
				end
				mem32[t0 + RtlDesc.opts1] = a1:32
				i_s += 1
			end

			rva_s = mem64[st_s + RtlState.tx_ring_va]
			iova_p = mem64[st_s + RtlState.tx_buf_iova_ptr]
			i_s = 0
			while i_s <u NTX do
				t0 := i_s
				t0 <<= 4
				t0 += rva_s
				t1 = mem64[iova_p + i_s * 8]
				mem64[t0 + RtlDesc.addr] = t1
				a0 = 0
				mem32[t0 + RtlDesc.opts2] = a0:32
				a1 = 0
				if i_s == RING_MASK then
					movi @a1, DESC_EOR
				end
				mem32[t0 + RtlDesc.opts1] = a1:32
				i_s += 1
			end

			a0 := st_s
			a1 = DMA_RX_RING
			a2 = 0
			movi @a3, RING_BYTES
			a4 = SYNC_FOR_DEV
			invoke _op_dma_sync

			a0 := st_s
			a1 = DMA_TX_RING
			a2 = 0
			movi @a3, RING_BYTES
			a4 = SYNC_FOR_DEV
			invoke _op_dma_sync

			a0 := st_s
			invoke _op_barrier

			t0 = 0
			mem32[st_s + RtlState.rx_cur] = t0:32
			mem32[st_s + RtlState.tx_cur] = t0:32
			mem32[st_s + RtlState.last_rx_csum] = t0:32
			mem32[st_s + RtlState.last_rx_opts1] = t0:32

			// 5. Unlock Cfg9346 (0x50 = 0xC0) and program C+ engine registers
			a0 := st_s
			a1 = REG_CFG9346
			a2 = CFG9346_UNLOCK
			invoke _op_wr8

			a0 := st_s
			a1 = REG_CPLUS_CMD
			invoke _op_rd16
			a2 := r0
			a2 |= CPLUS_RX_CHKSUM
			a0 := st_s
			a1 = REG_CPLUS_CMD
			invoke _op_wr16

			a0 := st_s
			a1 = REG_RX_MAX_SIZE
			movi @a2, BUF_SIZE
			invoke _op_wr16

			a0 := st_s
			a1 = REG_MAX_TX_PKT_SIZE
			if gen_s >=u GEN_8125 then
				a2 = MAX_TX_PKT_8125
			else
				a2 = MAX_TX_PKT_8168
			end
			invoke _op_wr8

			rva_s = mem64[st_s + RtlState.rx_ring_iova]
			a0 := st_s
			a1 = REG_RDSAR_LO
			a2 := rva_s
			movi @t0, 0xffffffff
			a2 &= t0
			invoke _op_wr32

			a0 := st_s
			a1 = REG_RDSAR_HI
			a2 := rva_s
			a2 >>= 32
			invoke _op_wr32

			rva_s = mem64[st_s + RtlState.tx_ring_iova]
			a0 := st_s
			a1 = REG_TNPDS_LO
			a2 := rva_s
			movi @t0, 0xffffffff
			a2 &= t0
			invoke _op_wr32

			a0 := st_s
			a1 = REG_TNPDS_HI
			a2 := rva_s
			a2 >>= 32
			invoke _op_wr32

			a0 := st_s
			a1 = REG_TX_CONFIG
			movi @a2, TX_CONFIG_INIT
			invoke _op_wr32

			a0 := st_s
			a1 = 0
			a2 = 0
			invoke set_multicast

			a0 := st_s
			a1 = REG_INTR_MITIGATE
			if gen_s >=u GEN_8125 then
				a2 = INTR_MITIGATE_8125
			else
				movi @a2, INTR_MITIGATE_8168
			end
			invoke _op_wr16

			a0 := st_s
			a1 = REG_CFG9346
			a2 = CFG9346_LOCK
			invoke _op_wr8

			// 6. PHY bring-up: clear BMCR.PDOWN & enable 1G / 2.5G / 5G autonegotiation
			a0 := st_s
			a1 = mii.BMCR
			addr_stack @a2, frame.phy_val
			invoke phy_read
			if r0 ~= STATUS_OK then
				goto .done
			end
			rva_s = mem16[stack + frame.phy_val]
			movi @t0, 0xf7ff
			rva_s &= t0
			a0 := st_s
			a1 = mii.BMCR
			a2 := rva_s
			invoke phy_write
			if r0 ~= STATUS_OK then
				goto .done
			end

			a0 := st_s
			a1 = mii.ANAR
			addr_stack @a2, frame.phy_val
			invoke phy_read
			if r0 ~= STATUS_OK then
				goto .done
			end
			a2 = mem16[stack + frame.phy_val]
			movi @t0, mii.ADVERTISE_10_100_ALL
			a2 |= t0
			a0 := st_s
			a1 = mii.ANAR
			invoke phy_write
			if r0 ~= STATUS_OK then
				goto .done
			end

			a0 := st_s
			a1 = mii.GBCR
			addr_stack @a2, frame.phy_val
			invoke phy_read
			if r0 ~= STATUS_OK then
				goto .done
			end
			a2 = mem16[stack + frame.phy_val]
			movi @t0, mii.GBCR_1000FULL
			a2 |= t0
			a0 := st_s
			a1 = mii.GBCR
			invoke phy_write
			if r0 ~= STATUS_OK then
				goto .done
			end

			if gen_s >=u GEN_8125 then
				a0 := st_s
				movi @a1, GPHY_OCP_AN_10G_CTL
				addr_stack @a2, frame.phy_val
				invoke phy_ocp_read
				if r0 ~= STATUS_OK then
					goto .done
				end
				a2 = mem16[stack + frame.phy_val]
				if gen_s == GEN_8126 then
					movi @t0, GPHY_ADV_2500M | GPHY_ADV_5000M
				else
					movi @t0, GPHY_ADV_2500M
				end
				a2 |= t0
				a0 := st_s
				movi @a1, GPHY_OCP_AN_10G_CTL
				invoke phy_ocp_write
				if r0 ~= STATUS_OK then
					goto .done
				end
			end

			a2 := rva_s
			movi @t0, mii.BMCR_ANENABLE | mii.BMCR_ANRESTART
			a2 |= t0
			a0 := st_s
			a1 = mii.BMCR
			invoke phy_write
			if r0 ~= STATUS_OK then
				goto .done
			end

			// 7. Enable TX + RX in ChipCmd & configure RxConfig
			a0 := st_s
			a1 = REG_CHIP_CMD
			a2 = CMD_TX_ENABLE | CMD_RX_ENABLE
			invoke _op_wr8

			a0 := st_s
			a1 = REG_RX_CONFIG
			movi @a2, RX_CONFIG_INIT
			invoke _op_wr32

			// 8. Clear stale ISR & unmask IRQs
			a0 := st_s
			invoke handle_irq

			if gen_s >=u GEN_8125 then
				a0 := st_s
				a1 = REG_IMR0_8125
				a2 = IRQ_MASK_DEFAULT
				invoke _op_wr32
			else
				a0 := st_s
				a1 = REG_IMR_8168
				a2 = IRQ_MASK_DEFAULT
				invoke _op_wr16
			end

			r0 = STATUS_OK
			.done:
		end
		ret
	end

tx_submit:
	do
		let st_s @ abi.s0, idx_s @ abi.s1, flen_s @ abi.s2, desc_s @ abi.s3, csum_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(spins: u64, src_p: u64, start_ns: u64), align 16
			if a0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			if a1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			st_s := a0
			mem64[stack + frame.src_p] = a1
			movi @t0, 0xffffffff
			flen_s := a2
			flen_s &= t0
			csum_s := a3
			csum_s &= t0

			if flen_s <u MIN_FRAME then
				r0 = ERR_INVAL
				goto .done
			end
			movi @t0, MAX_FRAME
			if flen_s >u t0 then
				r0 = ERR_RANGE
				goto .done
			end

			idx_s:32 = mem32[st_s + RtlState.tx_cur]
			idx_s &= RING_MASK

			a0 = mem64[st_s + RtlState.tx_buf_va]
			t0 := idx_s
			t0 <<= 11
			a0 += t0
			a1 = mem64[stack + frame.src_p]
			a2 := flen_s
			invoke mem.copy

			a0 := st_s
			a1 = DMA_TX_BUF
			a2 := idx_s
			a2 <<= 11
			a3 := flen_s
			a4 = SYNC_FOR_DEV
			invoke _op_dma_sync

			desc_s = mem64[st_s + RtlState.tx_ring_va]
			t0 := idx_s
			t0 <<= 4
			desc_s += t0

			t1 = mem64[st_s + RtlState.tx_buf_iova_ptr]
			t0 = mem64[t1 + idx_s * 8]
			mem64[desc_s + RtlDesc.addr] = t0
			mem32[desc_s + RtlDesc.opts2] = csum_s:32

			a0 := st_s
			a1 = DMA_TX_RING
			a2 = 0
			movi @a3, RING_BYTES
			a4 = SYNC_FOR_DEV
			invoke _op_dma_sync
			a0 := st_s
			invoke _op_barrier

			movi @t0, DESC_OWN | DESC_FS_LS
			t0 |= flen_s
			if idx_s == RING_MASK then
				movi @t1, DESC_EOR
				t0 |= t1
			end
			mem32[desc_s + RtlDesc.opts1] = t0:32

			a0 := st_s
			a1 = DMA_TX_RING
			a2 = 0
			movi @a3, RING_BYTES
			a4 = SYNC_FOR_DEV
			invoke _op_dma_sync
			a0 := st_s
			invoke _op_barrier

			t0 := idx_s
			t0 += 1
			t0 &= RING_MASK
			mem32[st_s + RtlState.tx_cur] = t0:32

			t0:32 = mem32[st_s + RtlState.gen]
			if t0:32 >=u GEN_8125 then
				a0 := st_s
				a1 = REG_TPPOLL_8125
				a2 = TPPOLL_NPQ_8125
				invoke _op_wr16
			else
				a0 := st_s
				a1 = REG_TPPOLL
				a2 = TPPOLL_NPQ_8168
				invoke _op_wr8
			end

			a0 := st_s
			invoke _op_clock
			mem64[stack + frame.start_ns] = r0
			t0 = 0
			mem64[stack + frame.spins] = t0

			while t0 <u 1000 do
				a0 := st_s
				a1 = DMA_TX_RING
				a2 = 0
				movi @a3, RING_BYTES
				a4 = SYNC_FOR_CPU
				invoke _op_dma_sync
				a0 := st_s
				invoke _op_barrier

				t0:32 = mem32[desc_s + RtlDesc.opts1]
				movi @t1, DESC_OWN
				t0 &= t1
				if t0 == 0 then
					t0 = mem64[st_s + RtlState.tx_packets]
					t0 += 1
					mem64[st_s + RtlState.tx_packets] = t0
					r0 = STATUS_OK
					goto .done
				end

				t0 = mem64[stack + frame.spins]
				t0 += 1
				mem64[stack + frame.spins] = t0
				if t0 <=u 16 then
					if_arch x86
						pause
					elseif_arch aarch64
						yield
					end
				else
					a0 := st_s
					invoke _op_clock
					t0 := r0
					t1 = mem64[stack + frame.start_ns]
					t0 -= t1
					movi @t1, TX_TIMEOUT_NS
					if t0 >=u t1 then
						r0 = ERR_TIMED_OUT
						goto .done
					end
					a0 := st_s
					movi @a1, SLEEP_STEP_NS
					invoke _op_sleep
				end
				t0 = mem64[stack + frame.spins]
			end
			r0 = ERR_TIMED_OUT
			.done:
		end
		ret
	end

rx_poll:
	do
		let st_s @ abi.s0, out_s @ abi.s1, idx_s @ abi.s2, desc_s @ abi.s3, opts1_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rlen: u64, cap: u64, tries: u64), align 16
			if a0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			if a1 == 0 then
				r0 = ERR_INVAL
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				r0 = ERR_INVAL
				goto .done
			end

			st_s := a0
			out_s := a1
			movi @t0, 0xffffffff
			a2 &= t0
			mem64[stack + frame.cap] = a2
			t0 = NRX
			mem64[stack + frame.tries] = t0

			while t0 ~= 0 do
				a0 := st_s
				a1 = DMA_RX_RING
				a2 = 0
				movi @a3, RING_BYTES
				a4 = SYNC_FOR_CPU
				invoke _op_dma_sync
				a0 := st_s
				invoke _op_barrier

				idx_s:32 = mem32[st_s + RtlState.rx_cur]
				idx_s &= RING_MASK
				desc_s = mem64[st_s + RtlState.rx_ring_va]
				t0 := idx_s
				t0 <<= 4
				desc_s += t0

				opts1_s:32 = mem32[desc_s + RtlDesc.opts1]
				movi @t0, DESC_OWN
				t0 &= opts1_s
				if t0 ~= 0 then
					r0 = ERR_AGAIN
					goto .done
				end

				movi @t0, DESC_FS_LS
				t1 := opts1_s
				t1 &= t0
				if t1 == t0 then
					movi @t0, DESC_RX_RES
					t1 := opts1_s
					t1 &= t0
					if t1 == 0 then
						t0 := opts1_s
						t0 &= DESC_RX_LEN_MASK
						if t0 >=u MIN_RAW_RX_BYTES then
							goto .valid_rx
						end
					end
				end

				// Error / fragmented / runt frame: count error, refill descriptor, advance rx_cur
				t0 = mem64[st_s + RtlState.rx_errors]
				t0 += 1
				mem64[st_s + RtlState.rx_errors] = t0

				t1 = mem64[st_s + RtlState.rx_buf_iova_ptr]
				t0 = mem64[t1 + idx_s * 8]
				mem64[desc_s + RtlDesc.addr] = t0
				t0 = 0
				mem32[desc_s + RtlDesc.opts2] = t0:32
				movi @t0, DESC_OWN | BUF_SIZE
				if idx_s == RING_MASK then
					movi @t1, DESC_EOR
					t0 |= t1
				end
				mem32[desc_s + RtlDesc.opts1] = t0:32

				a0 := st_s
				a1 = DMA_RX_RING
				a2 = 0
				movi @a3, RING_BYTES
				a4 = SYNC_FOR_DEV
				invoke _op_dma_sync
				a0 := st_s
				invoke _op_barrier

				t0 := idx_s
				t0 += 1
				t0 &= RING_MASK
				mem32[st_s + RtlState.rx_cur] = t0:32

				t0 = mem64[stack + frame.tries]
				t0 -= 1
				mem64[stack + frame.tries] = t0
			end
			r0 = ERR_AGAIN
			goto .done

			.valid_rx:
			t0 := opts1_s
			t0 &= DESC_RX_LEN_MASK
			t0 -= FCS_BYTES
			movi @t1, MAX_FRAME
			if t0 >u t1 then
				t0 := t1
			end
			mem64[stack + frame.rlen] = t0

			mem32[st_s + RtlState.last_rx_opts1] = opts1_s:32
			t0 := opts1_s
			t0 >>= DESC_RX_PROTO_SHIFT
			t0 &= 3
			if t0 == 0 then
				t1 = RX_CSUM_NONE
				mem32[st_s + RtlState.last_rx_csum] = t1:32
			else
				movi @t1, DESC_RX_IPF
				t1 &= opts1_s
				if t1 ~= 0 then
					t1 = RX_CSUM_BAD_IP
					mem32[st_s + RtlState.last_rx_csum] = t1:32
					t1 = mem64[st_s + RtlState.rx_csum_errors]
					t1 += 1
					mem64[st_s + RtlState.rx_csum_errors] = t1
				elseif t0 == 1 then
					movi @t1, DESC_RX_TCPF
					t1 &= opts1_s
					if t1 ~= 0 then
						t1 = RX_CSUM_BAD_L4
						mem32[st_s + RtlState.last_rx_csum] = t1:32
						t1 = mem64[st_s + RtlState.rx_csum_errors]
						t1 += 1
						mem64[st_s + RtlState.rx_csum_errors] = t1
					else
						t1 = RX_CSUM_GOOD
						mem32[st_s + RtlState.last_rx_csum] = t1:32
						t1 = mem64[st_s + RtlState.rx_csum_good]
						t1 += 1
						mem64[st_s + RtlState.rx_csum_good] = t1
					end
				elseif t0 == 2 then
					movi @t1, DESC_RX_UDPF
					t1 &= opts1_s
					if t1 ~= 0 then
						t1 = RX_CSUM_BAD_L4
						mem32[st_s + RtlState.last_rx_csum] = t1:32
						t1 = mem64[st_s + RtlState.rx_csum_errors]
						t1 += 1
						mem64[st_s + RtlState.rx_csum_errors] = t1
					else
						t1 = RX_CSUM_GOOD
						mem32[st_s + RtlState.last_rx_csum] = t1:32
						t1 = mem64[st_s + RtlState.rx_csum_good]
						t1 += 1
						mem64[st_s + RtlState.rx_csum_good] = t1
					end
				else
					t1 = RX_CSUM_GOOD
					mem32[st_s + RtlState.last_rx_csum] = t1:32
					t1 = mem64[st_s + RtlState.rx_csum_good]
					t1 += 1
					mem64[st_s + RtlState.rx_csum_good] = t1
				end
			end

			t0 = mem64[stack + frame.rlen]
			t1 = mem64[stack + frame.cap]
			if t0 <=u t1 then
				a0 := st_s
				a1 = DMA_RX_BUF
				a2 := idx_s
				a2 <<= 11
				a3 := t0
				a4 = SYNC_FOR_CPU
				invoke _op_dma_sync

				a0 := out_s
				a1 = mem64[st_s + RtlState.rx_buf_va]
				t0 := idx_s
				t0 <<= 11
				a1 += t0
				a2 = mem64[stack + frame.rlen]
				invoke mem.copy
			end

			// Refill RX descriptor with OWN | (EOR if last) | 2048 & sync FOR_DEV
			t1 = mem64[st_s + RtlState.rx_buf_iova_ptr]
			t0 = mem64[t1 + idx_s * 8]
			mem64[desc_s + RtlDesc.addr] = t0
			t0 = 0
			mem32[desc_s + RtlDesc.opts2] = t0:32
			movi @t0, DESC_OWN | BUF_SIZE
			if idx_s == RING_MASK then
				movi @t1, DESC_EOR
				t0 |= t1
			end
			mem32[desc_s + RtlDesc.opts1] = t0:32

			a0 := st_s
			a1 = DMA_RX_RING
			a2 = 0
			movi @a3, RING_BYTES
			a4 = SYNC_FOR_DEV
			invoke _op_dma_sync
			a0 := st_s
			invoke _op_barrier

			t0 := idx_s
			t0 += 1
			t0 &= RING_MASK
			mem32[st_s + RtlState.rx_cur] = t0:32

			t0 = mem64[stack + frame.rlen]
			t1 = mem64[stack + frame.cap]
			if t0 >u t1 then
				r0 = ERR_RANGE
				goto .done
			end

			t1 = mem64[st_s + RtlState.rx_packets]
			t1 += 1
			mem64[st_s + RtlState.rx_packets] = t1
			r0 := t0
			.done:
		end
		ret
	end

quiesce:
	do
		let st_s @ abi.s0, i_s @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				goto .done
			end
			t0 = mem64[a0 + RtlState.ops]
			if t0 == 0 then
				goto .done
			end

			st_s := a0
			a0 := st_s
			invoke mask_irqs
			a0 := st_s
			invoke handle_irq

			a0 := st_s
			a1 = REG_RX_CONFIG
			a2 = 0
			invoke _op_wr32

			a0 := st_s
			a1 = REG_CHIP_CMD
			a2 = 0
			invoke _op_wr8

			a0 := st_s
			a1 = REG_CHIP_CMD
			a2 = CMD_RESET
			invoke _op_wr8

			i_s = RESET_POLLS
			while i_s ~= 0 do
				a0 := st_s
				a1 = REG_CHIP_CMD
				invoke _op_rd8
				r0 &= CMD_RESET
				if r0 == 0 then
					break
				end
				a0 := st_s
				movi @a1, SLEEP_STEP_NS
				invoke _op_sleep
				i_s -= 1
			end

			a0 := st_s
			invoke mask_irqs
			a0 := st_s
			invoke handle_irq
			.done:
		end
		ret
	end

end

// ---- Typed Callback Contracts ----
contract cb_read
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract cb_write
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_max 128
			stack_net 0
		end

		contract cb_sleep
			callback
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 192
				stack_net 0
			end

			contract cb_clock
				callback
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile_gp, flags
					stack_max 128
					stack_net 0
				end

				contract cb_dma_sync
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
						outputs   none
						clobbers  abi.volatile_gp, flags
						stack_max 128
						stack_net 0
					end

					contract cb_barrier
						callback
							inputs    abi.arg0
							outputs   none
							clobbers  abi.volatile_gp, flags
							stack_max 64
							stack_net 0
						end
