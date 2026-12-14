// std/abi/nvidia_rm.asm — Layer 0: NVIDIA RM / nvdriver Linux Escape IOCTL ABI (0 bytes emitted)
// Dependencies: none (strictly Layer 0, matches nvdriver/nvidia_rs.ko & stock nvidia.ko).

module_version 1, 0, 0

// ---- Linux Generic ioctl Constants (self-contained Layer 0) ----
NV_IOC_WRITE     = 1
NV_IOC_READ      = 2
NV_IOC_READWRITE = 3
NV_IOC_TYPESHIFT = 8
NV_IOC_SIZESHIFT = 16
NV_IOC_DIRSHIFT  = 30

NV_IOCTL_MAGIC = 0x46 // 'F'

// ---- RM Status Codes ----
NV_OK                         = 0x00
NV_ERR_INSUFFICIENT_RESOURCES = 0x1a
NV_ERR_INVALID_ARGUMENT       = 0x1f
NV_ERR_INVALID_CLASS          = 0x22
NV_ERR_INVALID_LOCK_STATE     = 0x2f
NV_ERR_NOT_SUPPORTED          = 0x56
NV_ERR_STATE_IN_USE           = 0x63

// ---- RM Escape Numbers ----
NV_ESC_RM_ALLOC_MEMORY      = 0x27
NV_ESC_RM_FREE              = 0x29
NV_ESC_RM_CONTROL           = 0x2a
NV_ESC_RM_ALLOC             = 0x2b
NV_ESC_RM_DUP_OBJECT        = 0x34
NV_ESC_RM_IDLE_CHANNELS     = 0x41
NV_ESC_RM_VID_HEAP_CONTROL  = 0x4a
NV_ESC_RM_MAP_MEMORY        = 0x4e
NV_ESC_RM_UNMAP_MEMORY      = 0x4f
NV_ESC_RM_MAP_MEMORY_DMA    = 0x57
NV_ESC_RM_UNMAP_MEMORY_DMA  = 0x58
NV_ESC_CARD_INFO            = 0xc8
NV_ESC_REGISTER_FD          = 0xc9
NV_ESC_CHECK_VERSION_STR    = 0xd2
NV_ESC_ATTACH_GPUS_TO_FD    = 0xd4
NV_ESC_SYS_PARAMS           = 0xd6
NV_ESC_WAIT_OPEN_COMPLETE   = 0xda

// ---- Core RM Object Classes ----
NV01_ROOT_CLIENT             = 0x00000041
NV01_DEVICE_0                = 0x00000080
NV20_SUBDEVICE_0             = 0x00002080
FERMI_VASPACE_A              = 0x000090f1
FERMI_CONTEXT_SHARE_A        = 0x00009067
KEPLER_CHANNEL_GROUP_A       = 0x0000a06c
NV01_MEMORY_SYSTEM           = 0x0000003e
NV01_MEMORY_LOCAL_USER       = 0x00000040
NV50_MEMORY_VIRTUAL          = 0x000050a0
NV01_MEMORY_SYSTEM_OS_DESC   = 0x00000071

// Usermode doorbell classes (64 KiB BAR0 window; doorbell write at +0x90)
NV_CLS_VOLTA_USERMODE_A      = 0xc361
NV_CLS_TURING_USERMODE_A     = 0xc461
NV_CLS_HOPPER_USERMODE_A     = 0xc661
NV_CLS_BLACKWELL_USERMODE_A  = 0xc761

// ---- RM Control Commands ----
NVA06C_CTRL_CMD_GPFIFO_SCHEDULE            = 0xa06c0101
NVA06F_CTRL_CMD_GPFIFO_SCHEDULE            = 0xa06f0103
NVC36F_CTRL_CMD_GPFIFO_GET_WORK_SUBMIT_TOK = 0xc36f0108

// ---- RM Memory Allocation & DMA Mapping Flags ----
NV_MEM_ATTR_COHERENCY_CACHED     = 0x00000000
NV_MEM_ATTR_COHERENCY_UNCACHED   = 0x00000001
NV_MEM_ATTR_COHERENCY_WRITECOMB  = 0x00000002
NV_MEM_DMA_FLAG_USE_VIRT_KIND    = 0x00000008
NV_MEM_DMA_FLAG_OFFSET_FIXED     = 0x00008000
NV_MEM_DMA_FLAG_PTE_KIND_OVR     = 0x00080000

// ---- USERD & Doorbell MMIO Offsets ----
NV_USERD_SLOT_SIZE          = 512
NV_USERD_GP_GET_OFF         = 0x88
NV_USERD_GP_PUT_OFF         = 0x8c
NV_USERMODE_DOORBELL_OFF    = 0x90

// ---- Wire Structs ----

struct NvRmApiVersion
	cmd:            u32
	reply:          u32
	version_string: u8[64]
end
assert NvRmApiVersion.SIZE == 72
assert NvRmApiVersion.version_string == 8

struct NvRmPciInfo
	domain:    u32
	bus:       u8
	slot:      u8
	function:  u8
	_pad0:     u8
	vendor_id: u16
	device_id: u16
end
assert NvRmPciInfo.SIZE == 12
assert NvRmPciInfo.vendor_id == 8
assert NvRmPciInfo.device_id == 10

struct NvRmCardInfo
	valid:          u8
	_pad0:          u8[3]
	pci_info:       NvRmPciInfo
	gpu_id:         u32
	interrupt_line: u16
	_pad1:          u16
	reg_address:    u64
	reg_size:       u64
	fb_address:     u64
	fb_size:        u64
	minor_number:   u32
	dev_name:       u8[10]
	_pad2:          u8[2]
end
assert NvRmCardInfo.SIZE == 72
assert NvRmCardInfo.pci_info == 4
assert NvRmCardInfo.gpu_id == 16
assert NvRmCardInfo.reg_address == 24
assert NvRmCardInfo.fb_address == 40
assert NvRmCardInfo.minor_number == 56
assert NvRmCardInfo.dev_name == 60

struct NvRmRegisterFd
	ctl_fd: i32
end
assert NvRmRegisterFd.SIZE == 4

struct NvRmAlloc
	h_root:      u32
	h_parent:    u32
	h_new:       u32
	class_id:    u32
	params:      u64
	rights:      u64
	params_size: u32
	flags:       u32
	status:      u32
	_pad0:       u32
end
assert NvRmAlloc.SIZE == 48
assert NvRmAlloc.class_id == 12
assert NvRmAlloc.params == 16
assert NvRmAlloc.params_size == 32
assert NvRmAlloc.status == 40

struct NvRmControl
	h_client:    u32
	h_object:    u32
	cmd:         u32
	flags:       u32
	params:      u64
	params_size: u32
	status:      u32
end
assert NvRmControl.SIZE == 32
assert NvRmControl.params == 16
assert NvRmControl.params_size == 24
assert NvRmControl.status == 28

struct NvRmFree
	h_root:   u32
	h_parent: u32
	h_object: u32
	status:   u32
end
assert NvRmFree.SIZE == 16
assert NvRmFree.status == 12

struct NvRmMapMemory
	h_client: u32
	h_device: u32
	h_memory: u32
	_pad0:    u32
	offset:   u64
	length:   u64
	address:  u64
	status:   u32
	flags:    u32
	fd:       i32
	_pad1:    u32
end
assert NvRmMapMemory.SIZE == 56
assert NvRmMapMemory.offset == 16
assert NvRmMapMemory.address == 32
assert NvRmMapMemory.status == 40
assert NvRmMapMemory.fd == 48

struct NvRmUnmapMemory
	h_client: u32
	h_device: u32
	h_memory: u32
	_pad0:    u32
	address:  u64
	status:   u32
	flags:    u32
end
assert NvRmUnmapMemory.SIZE == 32
assert NvRmUnmapMemory.status == 24

struct NvRmMapMemoryDma
	h_client:      u32
	h_device:      u32
	h_dma:         u32
	h_memory:      u32
	offset:        u64
	length:        u64
	flags:         u32
	flags2:        u32
	kind_override: u32
	_pad0:         u32
	dma_offset:    u64
	status:        u32
	_pad1:         u32
end
assert NvRmMapMemoryDma.SIZE == 64
assert NvRmMapMemoryDma.offset == 16
assert NvRmMapMemoryDma.flags == 32
assert NvRmMapMemoryDma.dma_offset == 48
assert NvRmMapMemoryDma.status == 56

struct NvRmUnmapMemoryDma
	h_client:   u32
	h_device:   u32
	h_dma:      u32
	h_memory:   u32
	flags:      u32
	_pad0:      u32
	dma_offset: u64
	size:       u64
	status:     u32
	_pad1:      u32
end
assert NvRmUnmapMemoryDma.SIZE == 48
assert NvRmUnmapMemoryDma.status == 40

// NV_MEMORY_ALLOCATION_PARAMS (128 bytes)
struct NvRmMemAllocParams
	owner:        u32
	mem_type:     u32
	flags:        u32
	width:        u32
	height:       u32
	pitch:        i32
	attr:         u32
	attr2:        u32
	format:       u32
	compr_covg:   u32
	zcull_covg:   u32
	_pad0:        u32
	range_lo:     u64
	range_hi:     u64
	size:         u64
	alignment:    u64
	offset:       u64
	limit:        u64
	address:      u64
	ctag_offset:  u32
	h_vaspace:    u32
	internal_flg: u32
	tag:          u32
	numa_node:    i32
	_pad1:        u32
end
assert NvRmMemAllocParams.SIZE == 128
assert NvRmMemAllocParams.size == 64
assert NvRmMemAllocParams.alignment == 72
assert NvRmMemAllocParams.offset == 80
assert NvRmMemAllocParams.address == 96

// NV_CHANNEL_ALLOC_PARAMS (R580 368-byte layout)
struct NvRmChannelAllocParams
	h_object_error:  u32         // +0x00
	h_object_buffer: u32         // +0x04
	gpfifo_offset:   u64         // +0x08
	gpfifo_entries:  u32         // +0x10
	flags:           u32         // +0x14
	h_context_share: u32         // +0x18
	h_vaspace:       u32         // +0x1c
	h_userd_memory:  u32[8]      // +0x20..0x3f
	userd_offset:    u64[8]      // +0x40..0x7f
	engine_type:     u32         // +0x80
	cid:             u32         // +0x84
	sub_device_id:   u32         // +0x88
	h_object_ecc:    u32         // +0x8c
	_reserved:       u8[224]     // +0x90..0x16f
end
assert NvRmChannelAllocParams.SIZE == 368
assert NvRmChannelAllocParams.gpfifo_offset == 0x08
assert NvRmChannelAllocParams.gpfifo_entries == 0x10
assert NvRmChannelAllocParams.h_vaspace == 0x1c
assert NvRmChannelAllocParams.h_userd_memory == 0x20
assert NvRmChannelAllocParams.userd_offset == 0x40
assert NvRmChannelAllocParams.engine_type == 0x80
assert NvRmChannelAllocParams.cid == 0x84

// NVA06F_CTRL_GPFIFO_SCHEDULE_PARAMS (3 bytes, padded to 4 for alignment)
struct NvRmGpfifoScheduleParams
	enable:      u8
	skip_submit: u8
	skip_enable: u8
	_pad0:       u8
end
assert NvRmGpfifoScheduleParams.SIZE == 4

struct NvRmWorkSubmitTokenParams
	token: u32
end
assert NvRmWorkSubmitTokenParams.SIZE == 4

// ---- RM IOCTL Numbers ----
NV_IOCTL_RM_FREE            = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmFree.SIZE           << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_RM_FREE
NV_IOCTL_RM_CONTROL         = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmControl.SIZE        << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_RM_CONTROL
NV_IOCTL_RM_ALLOC           = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmAlloc.SIZE          << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_RM_ALLOC
NV_IOCTL_RM_MAP_MEMORY      = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmMapMemory.SIZE      << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_RM_MAP_MEMORY
NV_IOCTL_RM_UNMAP_MEMORY    = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmUnmapMemory.SIZE    << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_RM_UNMAP_MEMORY
NV_IOCTL_RM_MAP_MEMORY_DMA  = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmMapMemoryDma.SIZE   << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_RM_MAP_MEMORY_DMA
NV_IOCTL_RM_UNMAP_MEMORY_DMA = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmUnmapMemoryDma.SIZE << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_RM_UNMAP_MEMORY_DMA
NV_IOCTL_CHECK_VERSION_STR  = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmApiVersion.SIZE     << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_CHECK_VERSION_STR
NV_IOCTL_REGISTER_FD        = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | (NvRmRegisterFd.SIZE     << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_REGISTER_FD
NV_IOCTL_CARD_INFO          = (NV_IOC_READWRITE << NV_IOC_DIRSHIFT) | ((NvRmCardInfo.SIZE * 32) << NV_IOC_SIZESHIFT) | (NV_IOCTL_MAGIC << NV_IOC_TYPESHIFT) | NV_ESC_CARD_INFO

assert NV_IOCTL_RM_FREE           == 0xc0104629
assert NV_IOCTL_RM_CONTROL        == 0xc020462a
assert NV_IOCTL_RM_ALLOC          == 0xc030462b
assert NV_IOCTL_RM_MAP_MEMORY     == 0xc038464e
assert NV_IOCTL_RM_UNMAP_MEMORY   == 0xc020464f
assert NV_IOCTL_RM_MAP_MEMORY_DMA == 0xc0404657
assert NV_IOCTL_CHECK_VERSION_STR == 0xc04846d2
assert NV_IOCTL_REGISTER_FD       == 0xc00446c9
assert NV_IOCTL_CARD_INFO         == 0xc90046c8
