// std/abi/uefi.asm — Layer 0: UEFI 2.10 System Table, Boot Services, GOP, EDID & Storage Protocols (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- Table Signatures ----
SYSTEM_TABLE_SIG     = 0x5453595320494249
BOOT_SERVICES_SIG    = 0x56524553544f4f42
RUNTIME_SERVICES_SIG = 0x56524553544e5552

// ---- EFI_STATUS Codes (64-bit) ----
STATUS_ERROR_BIT        = 0x8000000000000000
STATUS_SUCCESS          = 0
STATUS_LOAD_ERROR       = 0x8000000000000001 // advise:ignore enum-opportunity
STATUS_INVALID_PARAM    = 0x8000000000000002
STATUS_UNSUPPORTED      = 0x8000000000000003
STATUS_BAD_BUFFER_SIZE  = 0x8000000000000004
STATUS_BUFFER_TOO_SMALL = 0x8000000000000005
STATUS_NOT_READY        = 0x8000000000000006
STATUS_DEVICE_ERROR     = 0x8000000000000007
STATUS_WRITE_PROTECTED  = 0x8000000000000008
STATUS_OUT_OF_RESOURCES = 0x8000000000000009
STATUS_NOT_FOUND        = 0x800000000000000e
STATUS_ABORTED          = 0x8000000000000015
STATUS_TIMEOUT          = 0x8000000000000018

// ---- EFI_MEMORY_TYPE ----
MEM_RESERVED             = 0 // advise:ignore enum-opportunity
MEM_LOADER_CODE          = 1
MEM_LOADER_DATA          = 2
MEM_BOOT_SERVICES_CODE   = 3
MEM_BOOT_SERVICES_DATA   = 4
MEM_RUNTIME_CODE         = 5
MEM_RUNTIME_DATA         = 6
MEM_CONVENTIONAL         = 7
MEM_UNUSABLE             = 8
MEM_ACPI_RECLAIM         = 9
MEM_ACPI_NVS             = 10
MEM_MMIO                 = 11
MEM_MMIO_PORT_SPACE      = 12
MEM_PAL_CODE             = 13
MEM_PERSISTENT           = 14
MEM_MAX_TYPE             = 15

// ---- Memory Attributes ----
MEM_ATTR_UC      = 0x0000000000000001
MEM_ATTR_WC      = 0x0000000000000002
MEM_ATTR_WT      = 0x0000000000000004
MEM_ATTR_WB      = 0x0000000000000008
MEM_ATTR_WP      = 0x0000000000001000
MEM_ATTR_RP      = 0x0000000000002000
MEM_ATTR_XP      = 0x0000000000004000
MEM_ATTR_RO      = 0x0000000000020000
MEM_ATTR_RUNTIME = 0x8000000000000000

// ---- GOP Pixel Formats ----
PIXEL_RGBX_8BIT = 0 // advise:ignore enum-opportunity
PIXEL_BGRX_8BIT = 1
PIXEL_BIT_MASK  = 2
PIXEL_BLT_ONLY  = 3

// ---- File Open Modes ----
FILE_MODE_READ   = 0x0000000000000001
FILE_MODE_WRITE  = 0x0000000000000002
FILE_MODE_CREATE = 0x8000000000000000

// ---- Standard Protocol & Configuration Table GUIDs (little-endian 64-bit lo/hi pairs) ----
// ACPI 2.0 Table: 8868e871-e4f1-11d3-bc22-0080c73c8881
GUID_ACPI20_LO = 0x11d3e4f18868e871
GUID_ACPI20_HI = 0x81883cc7800022bc

// ACPI 1.0 Table: eb9d2d30-2d88-11d3-9a16-0090273fc14d
GUID_ACPI10_LO = 0x11d32d88eb9d2d30
GUID_ACPI10_HI = 0x4dc13f279000169a

// SMBIOS 3.0 Table: f2fd1544-9794-4a2c-992e-e5bbcf20e394
GUID_SMBIOS3_LO = 0x4a2c9794f2fd1544
GUID_SMBIOS3_HI = 0x94e320cfbbe52e99

// Flattened Device Tree (DTB): b1b621d5-f19c-41a5-830b-d9152c69aae0
GUID_DTB_LO = 0x41a5f19cb1b621d5
GUID_DTB_HI = 0xe0aa692c15d90b83

// Graphics Output Protocol: 9042a9de-23dc-4a38-96fb-7aded080516a
GUID_GOP_LO = 0x4a3823dc9042a9de
GUID_GOP_HI = 0x6a5180d0de7afb96

// EDID Active Protocol: bd8c1056-9f36-44ec-92a8-a6337f817986
GUID_EDID_ACTIVE_LO = 0x44ec9f36bd8c1056
GUID_EDID_ACTIVE_HI = 0x8679817f33a6a892

// EDID Discovered Protocol: 1c0c34f6-d380-41fa-a049-8ad06c1a66aa
GUID_EDID_DISCOVERED_LO = 0x41fad3801c0c34f6
GUID_EDID_DISCOVERED_HI = 0xaa661a6cd08a49a0

// Simple File System Protocol: 964e5b22-6459-11d2-8e39-00a0c969723b
GUID_SIMPLE_FS_LO = 0x11d26459964e5b22
GUID_SIMPLE_FS_HI = 0x3b7269c9a000398e

// Loaded Image Protocol: 5b1b31a1-9562-11d2-8e3f-00a0c969723b
GUID_LOADED_IMAGE_LO = 0x11d295625b1b31a1
GUID_LOADED_IMAGE_HI = 0x3b7269c9a0003f8e

// File Info: 09576e92-6d3f-11d2-8e39-00a0c969723b
GUID_FILE_INFO_LO = 0x11d26d3f09576e92
GUID_FILE_INFO_HI = 0x3b7269c9a000398e

// ---- UEFI 2.10 Structures ----
struct Guid, layout=c
	data1: u32
	data2: u16
	data3: u16
	data4: u8[8]
end
assert Guid.SIZE == 16

struct TableHeader, layout=c
	signature:   u64
	revision:    u32
	header_size: u32
	crc32:       u32
	reserved:    u32
end
assert TableHeader.SIZE == 24

struct MemoryDescriptor, layout=c
	mem_type:        u32
	_pad:            u32
	physical_start:  u64
	virtual_start:   u64
	number_of_pages: u64
	attribute:       u64
end
assert MemoryDescriptor.SIZE == 40

struct ConfigTable, layout=c
	vendor_guid:  u8[16]
	vendor_table: u64
end
assert ConfigTable.SIZE == 24

struct SystemTable, layout=c
	signature:          u64
	revision:           u32
	header_size:        u32
	crc32:              u32
	reserved:           u32
	firmware_vendor:    u64
	firmware_revision:  u32
	_pad:               u32
	console_in_handle:  u64
	con_in:             u64
	console_out_handle: u64
	con_out:            u64
	std_err_handle:     u64
	std_err:            u64
	runtime_services:   u64
	boot_services:      u64
	num_table_entries:  u64
	config_table:       u64
end
assert SystemTable.SIZE == 120

struct BootServices, layout=c
	signature:                     u64
	revision:                      u32
	header_size:                   u32
	crc32:                         u32
	reserved:                      u32
	raise_tpl:                     u64
	restore_tpl:                   u64
	allocate_pages:                u64
	free_pages:                    u64
	get_memory_map:                u64
	allocate_pool:                 u64
	free_pool:                     u64
	create_event:                  u64
	set_timer:                     u64
	wait_for_event:                u64
	signal_event:                  u64
	close_event:                   u64
	check_event:                   u64
	install_protocol_interface:    u64
	reinstall_protocol_interface:  u64
	uninstall_protocol_interface:  u64
	handle_protocol:               u64
	reserved_fn:                   u64
	register_protocol_notify:      u64
	locate_handle:                 u64
	locate_device_path:            u64
	install_configuration_table:   u64
	load_image:                    u64
	start_image:                   u64
	exit:                          u64
	unload_image:                  u64
	exit_boot_services:            u64
	get_next_monotonic_count:      u64
	stall:                         u64
	set_watchdog_timer:            u64
	connect_controller:            u64
	disconnect_controller:         u64
	open_protocol:                 u64
	close_protocol:                u64
	open_protocol_information:     u64
	protocols_per_handle:          u64
	locate_handle_buffer:          u64
	locate_protocol:               u64
	install_multiple_protocols:    u64
	uninstall_multiple_protocols:  u64
	calculate_crc32:               u64
	copy_mem:                      u64
	set_mem:                       u64
	create_event_ex:               u64
end
assert BootServices.SIZE == 376

struct GopModeInfo, layout=c
	version:             u32
	horizontal_res:      u32
	vertical_res:        u32
	pixel_format:        u32
	red_mask:            u32
	green_mask:          u32
	blue_mask:           u32
	reserved_mask:       u32
	pixels_per_scanline: u32
end
assert GopModeInfo.SIZE == 36

struct GopMode, layout=c
	max_mode:         u32
	mode:             u32
	info:             u64
	size_of_info:     u64
	framebuffer_base: u64
	framebuffer_size: u64
end
assert GopMode.SIZE == 40

struct Gop, layout=c
	query_mode: u64
	set_mode:   u64
	blt:        u64
	mode:       u64
end
assert Gop.SIZE == 32

struct EdidProtocol, layout=c
	size_of_edid: u32
	_pad:         u32
	edid:         u64
end
assert EdidProtocol.SIZE == 16

struct SimpleFileSystem, layout=c
	revision:    u64
	open_volume: u64
end
assert SimpleFileSystem.SIZE == 16

struct FileProtocol, layout=c
	revision:     u64
	open:         u64
	close:        u64
	remove:       u64
	read:         u64
	write:        u64
	get_position: u64
	set_position: u64
	get_info:     u64
	set_info:     u64
	flush:        u64
	open_ex:      u64
	read_ex:      u64
	write_ex:     u64
	flush_ex:     u64
end
assert FileProtocol.SIZE == 120

struct LoadedImage, layout=c
	revision:          u32
	_pad0:             u32
	parent_handle:     u64
	system_table:      u64
	device_handle:     u64
	file_path:         u64
	reserved:          u64
	load_options_size: u32
	_pad1:             u32
	load_options:      u64
	image_base:        u64
	image_size:        u64
	image_code_type:   u32
	image_data_type:   u32
	unload:            u64
end
assert LoadedImage.SIZE == 96
