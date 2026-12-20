// std/abi/vfio.asm — Layer 0: Linux VFIO, IOMMUFD & USBFS UAPI Constants & Structs (0 bytes emitted)
// Verified against /usr/include/linux/{vfio.h,iommufd.h,usbdevice_fs.h}.
// Prefix-free exports: callers write vfio.GET_API_VERSION, vfio.DEVICE_GET_INFO, vfio.IOMMU_IOAS_MAP.
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- Linux VFIO Constants & Ioctls ----
API_VERSION   = 0
TYPE1_IOMMU   = 1
TYPE1v2_IOMMU = 3

GET_API_VERSION          = 0x3B64 // advise:ignore enum-opportunity
CHECK_EXTENSION          = 0x3B65
SET_IOMMU                = 0x3B66
GROUP_GET_STATUS         = 0x3B67 // advise:ignore enum-opportunity
GROUP_SET_CONTAINER      = 0x3B68
GROUP_UNSET_CONTAINER    = 0x3B69
GROUP_GET_DEVICE_FD      = 0x3B6A
DEVICE_GET_INFO          = 0x3B6B // advise:ignore enum-opportunity
DEVICE_GET_REGION_INFO   = 0x3B6C
DEVICE_GET_IRQ_INFO      = 0x3B6D
DEVICE_SET_IRQS          = 0x3B6E
DEVICE_RESET             = 0x3B6F
IOMMU_MAP_DMA            = 0x3B71
IOMMU_UNMAP_DMA          = 0x3B72
DEVICE_BIND_IOMMUFD      = 0x3B76
DEVICE_ATTACH_IOMMUFD_PT = 0x3B77
DEVICE_DETACH_IOMMUFD_PT = 0x3B78

GROUP_FLAGS_VIABLE        = 1 << 0
GROUP_FLAGS_CONTAINER_SET = 1 << 1

PCI_BAR0_REGION_INDEX   = 0 // advise:ignore enum-opportunity
PCI_BAR1_REGION_INDEX   = 1
PCI_BAR2_REGION_INDEX   = 2
PCI_BAR3_REGION_INDEX   = 3
PCI_BAR4_REGION_INDEX   = 4
PCI_BAR5_REGION_INDEX   = 5
PCI_ROM_REGION_INDEX    = 6
PCI_CONFIG_REGION_INDEX = 7
PCI_VGA_REGION_INDEX    = 8

PCI_INTX_IRQ_INDEX = 0 // advise:ignore enum-opportunity
PCI_MSI_IRQ_INDEX  = 1
PCI_MSIX_IRQ_INDEX = 2

REGION_INFO_FLAG_READ  = 1 << 0
REGION_INFO_FLAG_WRITE = 1 << 1
REGION_INFO_FLAG_MMAP  = 1 << 2
REGION_INFO_FLAG_CAPS  = 1 << 3

IRQ_SET_DATA_NONE      = 1 << 0
IRQ_SET_DATA_BOOL      = 1 << 1
IRQ_SET_DATA_EVENTFD   = 1 << 2
IRQ_SET_ACTION_MASK    = 1 << 3
IRQ_SET_ACTION_UNMASK  = 1 << 4
IRQ_SET_ACTION_TRIGGER = 1 << 5

DMA_MAP_FLAG_READ  = 1 << 0
DMA_MAP_FLAG_WRITE = 1 << 1

// ---- Linux IOMMUFD Constants & Ioctls ----
IOMMU_DESTROY          = 0x3B80 // advise:ignore enum-opportunity
IOMMU_IOAS_ALLOC       = 0x3B81
IOMMU_IOAS_IOVA_RANGES = 0x3B84
IOMMU_IOAS_MAP         = 0x3B85
IOMMU_IOAS_UNMAP       = 0x3B86

IOMMU_IOAS_MAP_FIXED_IOVA = 1 << 0
IOMMU_IOAS_MAP_WRITEABLE  = 1 << 1
IOMMU_IOAS_MAP_READABLE   = 1 << 2

// ---- Linux USBFS Constants & Ioctls ----
USBDEVFS_CONTROL          = 0xC0185500
USBDEVFS_BULK             = 0xC0185502
USBDEVFS_RESETEP          = 0x80045503
USBDEVFS_SETINTERFACE     = 0x80085504
USBDEVFS_SETCONFIGURATION = 0x80045505
USBDEVFS_GETDRIVER        = 0x41045508
USBDEVFS_SUBMITURB        = 0x8038550A
USBDEVFS_DISCARDURB       = 0x0000550B
USBDEVFS_REAPURBNDELAY    = 0x4008550D
USBDEVFS_CLAIMINTERFACE   = 0x8004550F
USBDEVFS_RELEASEINTERFACE = 0x80045510
USBDEVFS_IOCTL            = 0xC0105512
USBDEVFS_RESET            = 0x00005514
USBDEVFS_DISCONNECT       = 0x00005516
USBDEVFS_CONNECT          = 0x00005517

USBDEVFS_URB_TYPE_ISO       = 0 // advise:ignore enum-opportunity
USBDEVFS_URB_TYPE_INTERRUPT = 1
USBDEVFS_URB_TYPE_CONTROL   = 2
USBDEVFS_URB_TYPE_BULK      = 3

// ---- VFIO UAPI Structs ----
struct GroupStatus, layout=c
	argsz: u32
	flags: u32
end
assert GroupStatus.SIZE == 8

struct DeviceInfo, layout=c
	argsz:       u32
	flags:       u32
	num_regions: u32
	num_irqs:    u32
	cap_offset:  u32
	pad:         u32
end
assert DeviceInfo.SIZE == 24

struct RegionInfo, layout=c
	argsz:      u32
	flags:      u32
	index:      u32
	cap_offset: u32
	size:       u64
	offset:     u64
end
assert RegionInfo.SIZE == 32

struct IrqInfo, layout=c
	argsz: u32
	flags: u32
	index: u32
	count: u32
end
assert IrqInfo.SIZE == 16

struct IrqSet, layout=c
	argsz: u32
	flags: u32
	index: u32
	start: u32
	count: u32
end
assert IrqSet.SIZE == 20

struct DmaMap, layout=c
	argsz: u32
	flags: u32
	vaddr: u64
	iova:  u64
	size:  u64
end
assert DmaMap.SIZE == 32

struct DmaUnmap, layout=c
	argsz: u32
	flags: u32
	iova:  u64
	size:  u64
end
assert DmaUnmap.SIZE == 24

struct BindIommufd, layout=c
	argsz:          u32
	flags:          u32
	iommufd:        i32
	out_devid:      u32
	token_uuid_ptr: u64
end
assert BindIommufd.SIZE == 24

struct AttachIommufdPt, layout=c
	argsz: u32
	flags: u32
	pt_id: u32
	pasid: u32
end
assert AttachIommufdPt.SIZE == 16

struct DetachIommufdPt, layout=c
	argsz: u32
	flags: u32
	pasid: u32
end
assert DetachIommufdPt.SIZE == 12

// ---- IOMMUFD UAPI Structs ----
struct IommuDestroy, layout=c
	size: u32
	id:   u32
end
assert IommuDestroy.SIZE == 8

struct IommuIoasAlloc, layout=c
	size:        u32
	flags:       u32
	out_ioas_id: u32
end
assert IommuIoasAlloc.SIZE == 12

struct IommuIoasMap, layout=c
	size:     u32
	flags:    u32
	ioas_id:  u32
	reserved: u32
	user_va:  u64
	length:   u64
	iova:     u64
end
assert IommuIoasMap.SIZE == 40

struct IommuIoasUnmap, layout=c
	size:    u32
	ioas_id: u32
	iova:    u64
	length:  u64
end
assert IommuIoasUnmap.SIZE == 24

// ---- USBFS UAPI Structs ----
struct UsbfsCtrlTransfer, layout=c
	request_type: u8
	request:      u8
	value:        u16
	index:        u16
	length:       u16
	timeout:      u32
	pad:          u32
	data:         u64
end
assert UsbfsCtrlTransfer.SIZE == 24

struct UsbfsUrb, layout=c
	urb_type:          u8
	endpoint:          u8
	pad0:              u16
	status:            i32
	flags:             u32
	pad1:              u32
	buffer:            u64
	buffer_length:     i32
	actual_length:     i32
	start_frame:       i32
	number_of_packets: i32
	error_count:       i32
	signr:             u32
	user_context:      u64
end
assert UsbfsUrb.SIZE == 56

struct UsbfsIoctl, layout=c
	ifno:       i32
	ioctl_code: i32
	data:       u64
end
assert UsbfsIoctl.SIZE == 16
