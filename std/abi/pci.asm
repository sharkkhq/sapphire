// std/abi/pci.asm — Layer 0: PCI / PCIe Configuration Space, Capabilities & ECAM Definitions (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- Common Configuration Space Header Offsets (Types 0 & 1) ----
CFG_VENDOR_ID       = 0x00
CFG_DEVICE_ID       = 0x02
CFG_COMMAND         = 0x04
CFG_STATUS          = 0x06
CFG_REVISION_ID     = 0x08 // advise:ignore enum-opportunity
CFG_PROG_IF         = 0x09
CFG_SUBCLASS        = 0x0a
CFG_CLASS           = 0x0b
CFG_CACHE_LINE_SIZE = 0x0c
CFG_LATENCY_TIMER   = 0x0d
CFG_HEADER_TYPE     = 0x0e
CFG_BIST            = 0x0f

// ---- Type 0 (Endpoint) Configuration Offsets ----
CFG_BAR0             = 0x10
CFG_BAR1             = 0x14
CFG_BAR2             = 0x18
CFG_BAR3             = 0x1c
CFG_BAR4             = 0x20
CFG_BAR5             = 0x24
CFG_CARDBUS_CIS      = 0x28
CFG_SUBSYS_VENDOR_ID = 0x2c
CFG_SUBSYS_ID        = 0x2e
CFG_EXP_ROM_BASE     = 0x30
CFG_CAP_PTR          = 0x34
CFG_INT_LINE         = 0x3c // advise:ignore enum-opportunity
CFG_INT_PIN          = 0x3d
CFG_MIN_GNT          = 0x3e
CFG_MAX_LAT          = 0x3f

// ---- Type 1 (PCI-to-PCI Bridge) Configuration Offsets ----
CFG_PRIMARY_BUS      = 0x18 // advise:ignore enum-opportunity
CFG_SECONDARY_BUS    = 0x19
CFG_SUBORDINATE_BUS  = 0x1a
CFG_SEC_LATENCY      = 0x1b
CFG_IO_BASE          = 0x1c
CFG_IO_LIMIT         = 0x1d
CFG_SEC_STATUS       = 0x1e
CFG_MEM_BASE         = 0x20
CFG_MEM_LIMIT        = 0x22
CFG_PREF_MEM_BASE    = 0x24
CFG_PREF_MEM_LIMIT   = 0x26
CFG_PREF_BASE_UPPER  = 0x28
CFG_PREF_LIMIT_UPPER = 0x2c
CFG_IO_BASE_UPPER    = 0x30
CFG_IO_LIMIT_UPPER   = 0x32
CFG_BRIDGE_CTRL      = 0x3e

VENDOR_INVALID = 0xffff

// ---- Header Type Field ----
HEADER_TYPE_MASK     = 0x7f
HEADER_TYPE_ENDPOINT = 0x00 // advise:ignore enum-opportunity
HEADER_TYPE_BRIDGE   = 0x01
HEADER_TYPE_CARDBUS  = 0x02
HEADER_MULTIFUNC     = 0x80

// ---- Command Register Bits ----
CMD_IO_SPACE        = 1 << 0
CMD_MEM_SPACE       = 1 << 1
CMD_BUS_MASTER      = 1 << 2
CMD_SPECIAL_CYCLES  = 1 << 3
CMD_MWI_ENABLE      = 1 << 4
CMD_VGA_SNOOP       = 1 << 5
CMD_PARITY_ERR_RESP = 1 << 6
CMD_SERR_ENABLE     = 1 << 8
CMD_FAST_B2B        = 1 << 9
CMD_INTX_DISABLE    = 1 << 10

// ---- Status Register Bits ----
STATUS_INT               = 1 << 3
STATUS_CAP_LIST          = 1 << 4
STATUS_66MHZ             = 1 << 5
STATUS_FAST_B2B          = 1 << 7
STATUS_MASTER_DATA_PAR   = 1 << 8
STATUS_SIG_TARGET_ABORT  = 1 << 11
STATUS_REC_TARGET_ABORT  = 1 << 12
STATUS_REC_MASTER_ABORT  = 1 << 13
STATUS_SIG_SYSTEM_ERR    = 1 << 14
STATUS_PARITY_ERR        = 1 << 15

// ---- Base Address Register (BAR) Masks ----
BAR_IO_SPACE      = 0x00000001
BAR_MEM_TYPE_MASK = 0x00000006
BAR_MEM_32        = 0x00000000
BAR_MEM_64        = 0x00000004
BAR_MEM_PREFETCH  = 0x00000008
BAR_MEM_ADDR_MASK = 0xfffffff0
BAR_IO_ADDR_MASK  = 0xfffffffc

// ---- PCI Base Class Codes ----
CLASS_UNCLASSIFIED = 0x00 // advise:ignore enum-opportunity
CLASS_MASS_STORAGE = 0x01
CLASS_NETWORK      = 0x02
CLASS_DISPLAY      = 0x03
CLASS_MULTIMEDIA   = 0x04
CLASS_MEMORY       = 0x05
CLASS_BRIDGE       = 0x06
CLASS_COMM         = 0x07
CLASS_SYSTEM       = 0x08
CLASS_INPUT        = 0x09
CLASS_DOCK         = 0x0a
CLASS_PROCESSOR    = 0x0b
CLASS_SERIAL_BUS   = 0x0c
CLASS_WIRELESS     = 0x0d
CLASS_ACCEL        = 0x12

// ---- Common Subclasses & Programming Interfaces ----
SUBCLASS_STORAGE_SATA = 0x06
SUBCLASS_STORAGE_NVME = 0x08
SUBCLASS_NET_ETHERNET = 0x00
SUBCLASS_DISPLAY_VGA  = 0x00
SUBCLASS_DISPLAY_3D   = 0x02
SUBCLASS_BRIDGE_HOST  = 0x00
SUBCLASS_BRIDGE_PCI   = 0x04
SUBCLASS_SERIAL_USB   = 0x03

PROG_IF_AHCI = 0x01
PROG_IF_NVME = 0x02
PROG_IF_XHCI = 0x30

// ---- Standard Capability IDs (0x40..0xFF) ----
CAP_PM         = 0x01 // advise:ignore enum-opportunity
CAP_AGP        = 0x02
CAP_VPD        = 0x03
CAP_SLOTID     = 0x04
CAP_MSI        = 0x05
CAP_COMPACTPCI = 0x06
CAP_PCIX       = 0x07
CAP_HT         = 0x08
CAP_VENDOR     = 0x09
CAP_DEBUG      = 0x0a
CAP_SHPC       = 0x0c
CAP_SSVID      = 0x0d
CAP_PCIE       = 0x10 // advise:ignore enum-opportunity
CAP_MSIX       = 0x11
CAP_SATA       = 0x12
CAP_AF         = 0x13
CAP_EA         = 0x14

// ---- PCIe Extended Capability IDs (0x100..0xFFF) ----
EXT_CAP_START    = 0x100
EXT_CAP_LIMIT    = 0x1000
EXT_CAP_AER      = 0x0001 // advise:ignore enum-opportunity
EXT_CAP_VC       = 0x0002
EXT_CAP_DSN      = 0x0003
EXT_CAP_PWR      = 0x0004
EXT_CAP_RCLD     = 0x0005
EXT_CAP_ACS      = 0x000d // advise:ignore enum-opportunity
EXT_CAP_ARI      = 0x000e
EXT_CAP_ATS      = 0x000f
EXT_CAP_SRIOV    = 0x0010
EXT_CAP_MRIOV    = 0x0011
EXT_CAP_MCAST    = 0x0012
EXT_CAP_PRI      = 0x0013
EXT_CAP_REBAR    = 0x0015 // advise:ignore enum-opportunity
EXT_CAP_DPA      = 0x0016
EXT_CAP_TPH      = 0x0017
EXT_CAP_LTR      = 0x0018
EXT_CAP_SEC_PCIE = 0x0019
EXT_CAP_PASID    = 0x001b
EXT_CAP_DPC      = 0x001d
EXT_CAP_L1SS     = 0x001e
EXT_CAP_PTM      = 0x001f
EXT_CAP_DVSEC    = 0x0023
EXT_CAP_DOE      = 0x002e

// ---- ECAM Addressing & Walker Bounds ----
ECAM_FUNC_SIZE    = 4096
ECAM_BUS_SHIFT    = 20
ECAM_DEV_SHIFT    = 15
ECAM_FUNC_SHIFT   = 12
MAX_CAP_STEPS     = 48
MAX_EXT_CAP_STEPS = 96

// ---- Wire-Packed Configuration Structures ----
struct ConfigHeader
	vendor_id:       u16
	device_id:       u16
	command:         u16
	status:          u16
	revision_id:     u8
	prog_if:         u8
	subclass:        u8
	class_code:      u8
	cache_line_size: u8
	latency_timer:   u8
	header_type:     u8
	bist:            u8
	bar:             u32[6]
	cardbus_cis:     u32
	subsys_vendor:   u16
	subsys_id:       u16
	exp_rom_base:    u32
	cap_ptr:         u8
	reserved0:       u8[3]
	reserved1:       u32
	int_line:        u8
	int_pin:         u8
	min_gnt:         u8
	max_lat:         u8
end
assert ConfigHeader.SIZE == 64

struct CapHeader
	cap_id:   u8
	next_ptr: u8
end
assert CapHeader.SIZE == 2

struct ExtCapHeader
	header: u32
end
assert ExtCapHeader.SIZE == 4

struct MsiCap64
	cap_id:      u8
	next_ptr:    u8
	msg_ctrl:    u16
	msg_addr_lo: u32
	msg_addr_hi: u32
	msg_data:    u16
	reserved:    u16
	mask_bits:   u32
	pending:     u32
end
assert MsiCap64.SIZE == 24

struct MsixCap
	cap_id:   u8
	next_ptr: u8
	msg_ctrl: u16
	table:    u32
	pba:      u32
end
assert MsixCap.SIZE == 12

struct MsixTableEntry
	msg_addr_lo: u32
	msg_addr_hi: u32
	msg_data:    u32
	vector_ctrl: u32
end
assert MsixTableEntry.SIZE == 16
