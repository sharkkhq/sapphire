// std/hw/ahci.asm — Layer 0: AHCI 1.3.1 HBA/Port Registers, Command Table, PRDT & SATA FIS Structs (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- HBA Generic Host Control Register Offsets ----
HBA_CAP        = 0x00
HBA_GHC        = 0x04
HBA_IS         = 0x08
HBA_PI         = 0x0c
HBA_VS         = 0x10
HBA_CCC_CTL    = 0x14
HBA_CCC_PORTS  = 0x18
HBA_EM_LOC     = 0x1c
HBA_EM_CTL     = 0x20
HBA_CAP2       = 0x24
HBA_BOHC       = 0x28
HBA_PORTS_BASE = 0x100
HBA_PORT_SIZE  = 0x80

// ---- HBA Capability & Global Control Bits ----
CAP_S64A = 1 << 31
CAP_SNCQ = 1 << 30
CAP_SSS  = 1 << 27
CAP_NCS_SHIFT = 8
CAP_NCS_MASK  = 0x1f
CAP_NP_MASK   = 0x1f

GHC_HR = 1 << 0
GHC_IE = 1 << 1
GHC_AE = 1 << 31

// ---- Per-Port Register Offsets ----
PORT_CLB  = 0x00
PORT_CLBU = 0x04
PORT_FB   = 0x08
PORT_FBU  = 0x0c
PORT_IS   = 0x10
PORT_IE   = 0x14
PORT_CMD  = 0x18
PORT_TFD  = 0x20
PORT_SIG  = 0x24
PORT_SSTS = 0x28
PORT_SCTL = 0x2c
PORT_SERR = 0x30
PORT_SACT = 0x34
PORT_CI   = 0x38
PORT_SNTF = 0x3c
PORT_FBS  = 0x40

// ---- Port Command & Status Bits ----
CMD_ST  = 1 << 0
CMD_SUD = 1 << 1
CMD_POD = 1 << 2
CMD_FRE = 1 << 4
CMD_FR  = 1 << 14
CMD_CR  = 1 << 15

// ---- Task File Data Status Bits ----
TFD_ERR = 1 << 0
TFD_DRQ = 1 << 3
TFD_BSY = 1 << 7

// ---- SATA Device Signatures ----
SIG_ATA   = 0x00000101
SIG_ATAPI = 0xeb140101
SIG_SEMB  = 0xc33c0101
SIG_PM    = 0x96690101

// ---- SATA Frame Information Structure (FIS) Types ----
FIS_REG_H2D   = 0x27
FIS_REG_D2H   = 0x34
FIS_DMA_ACT   = 0x39
FIS_DMA_SETUP = 0x41
FIS_DATA      = 0x46
FIS_BIST      = 0x58
FIS_PIO_SETUP = 0x5f
FIS_DEV_BITS  = 0xa1

// ---- Command Header Flags ----
CMD_HDR_WRITE    = 1 << 6
CMD_HDR_ATAPI    = 1 << 5
CMD_HDR_PREFETCH = 1 << 7
CMD_HDR_CLEAR_B  = 1 << 10

// ---- Common ATA Commands ----
ATA_CMD_READ_DMA_EX    = 0x25
ATA_CMD_WRITE_DMA_EX   = 0x35
ATA_CMD_FLUSH_CACHE_EX = 0xea
ATA_CMD_IDENTIFY       = 0xec

// ---- AHCI & SATA Wire-Packed Structures ----
struct CmdHeader
	flags:    u16
	prdtl:    u16
	prdbc:    u32
	ctba:     u32
	ctbau:    u32
	reserved: u32[4]
end
assert CmdHeader.SIZE == 32

struct PrdtEntry
	dba:      u32
	dbau:     u32
	reserved: u32
	dbc_i:    u32
end
assert PrdtEntry.SIZE == 16

struct CmdTableHeader
	cfis:     u8[64]
	acmd:     u8[16]
	reserved: u8[48]
end
assert CmdTableHeader.SIZE == 128

struct FisRegH2d
	fis_type:  u8
	pmport_c:  u8
	command:   u8
	feature_l: u8
	lba0:      u8
	lba1:      u8
	lba2:      u8
	device:    u8
	lba3:      u8
	lba4:      u8
	lba5:      u8
	feature_h: u8
	count_l:   u8
	count_h:   u8
	icc:       u8
	control:   u8
	reserved:  u8[4]
end
assert FisRegH2d.SIZE == 20

struct FisRegD2h
	fis_type:  u8
	pmport_i:  u8
	status:    u8
	error:     u8
	lba0:      u8
	lba1:      u8
	lba2:      u8
	device:    u8
	lba3:      u8
	lba4:      u8
	lba5:      u8
	reserved0: u8
	count_l:   u8
	count_h:   u8
	reserved1: u8[6]
end
assert FisRegD2h.SIZE == 20

struct FisPioSetup
	fis_type:  u8
	pmport_di: u8
	status:    u8
	error:     u8
	lba0:      u8
	lba1:      u8
	lba2:      u8
	device:    u8
	lba3:      u8
	lba4:      u8
	lba5:      u8
	reserved0: u8
	count_l:   u8
	count_h:   u8
	reserved1: u8
	e_status:  u8
	tc:        u16
	reserved2: u8[2]
end
assert FisPioSetup.SIZE == 20

struct FisDmaSetup
	fis_type:        u8
	pmport_dia:      u8
	reserved0:       u8[2]
	dma_buf_id:      u64
	reserved1:       u32
	dma_buf_offset:  u32
	transfer_count:  u32
	reserved2:       u32
end
assert FisDmaSetup.SIZE == 28

struct ReceivedFis
	dsfis:    u8[28]
	pad0:     u8[4]
	psfis:    u8[20]
	pad1:     u8[12]
	rfis:     u8[20]
	pad2:     u8[4]
	sdbfis:   u8[8]
	ufis:     u8[64]
	reserved: u8[96]
end
assert ReceivedFis.SIZE == 256
