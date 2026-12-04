// Kyogre Standard Library — Layer 0: Windows PE32+ (ARM64 / x86-64) Binary Format Spec
// Emits 0 bytes on import. Zero dependencies.

// ---- Magic & Machine Constants ----
IMAGE_DOS_SIGNATURE     = 0x5A4D       // "MZ"
IMAGE_NT_SIGNATURE      = 0x00004550   // "PE\0\0"
IMAGE_NT_OPTIONAL_PE32  = 0x010B       // PE32 (32-bit)
IMAGE_NT_OPTIONAL_PE32P = 0x020B       // PE32+ (64-bit)

IMAGE_FILE_MACHINE_UNKNOWN = 0x0000
IMAGE_FILE_MACHINE_I386    = 0x014C
IMAGE_FILE_MACHINE_AMD64   = 0x8664
IMAGE_FILE_MACHINE_ARM64   = 0xAA64

// Native machine constant for the active Kyogre target architecture
if_arch aarch64
    PE_HOST_MACHINE = IMAGE_FILE_MACHINE_ARM64
elseif_arch x86
    PE_HOST_MACHINE = IMAGE_FILE_MACHINE_AMD64
else
    PE_HOST_MACHINE = IMAGE_FILE_MACHINE_AMD64
end

// ---- COFF File Characteristics ----
IMAGE_FILE_RELOCS_STRIPPED     = 0x0001
IMAGE_FILE_EXECUTABLE_IMAGE    = 0x0002
IMAGE_FILE_LARGE_ADDRESS_AWARE = 0x0020
IMAGE_FILE_32BIT_MACHINE       = 0x0100
IMAGE_FILE_DEBUG_STRIPPED      = 0x0200
IMAGE_FILE_SYSTEM              = 0x1000
IMAGE_FILE_DLL                 = 0x2000

// ---- Subsystems ----
IMAGE_SUBSYSTEM_UNKNOWN                  = 0
IMAGE_SUBSYSTEM_NATIVE                   = 1
IMAGE_SUBSYSTEM_WINDOWS_GUI              = 2
IMAGE_SUBSYSTEM_WINDOWS_CUI              = 3
IMAGE_SUBSYSTEM_EFI_APPLICATION          = 10
IMAGE_SUBSYSTEM_EFI_BOOT_SERVICE_DRIVER  = 11
IMAGE_SUBSYSTEM_EFI_RUNTIME_DRIVER       = 12

// ---- DLL Characteristics ----
IMAGE_DLLCHAR_HIGH_ENTROPY_VA = 0x0020
IMAGE_DLLCHAR_DYNAMIC_BASE    = 0x0040
IMAGE_DLLCHAR_FORCE_INTEGRITY = 0x0080
IMAGE_DLLCHAR_NX_COMPAT       = 0x0100
IMAGE_DLLCHAR_NO_ISOLATION    = 0x0200
IMAGE_DLLCHAR_NO_SEH          = 0x0400
IMAGE_DLLCHAR_NO_BIND         = 0x0800
IMAGE_DLLCHAR_APPCONTAINER    = 0x1000
IMAGE_DLLCHAR_WDM_DRIVER      = 0x2000
IMAGE_DLLCHAR_GUARD_CF        = 0x4000
IMAGE_DLLCHAR_TS_AWARE        = 0x8000

PE_DLLCHAR_DEFAULT = IMAGE_DLLCHAR_HIGH_ENTROPY_VA | IMAGE_DLLCHAR_DYNAMIC_BASE | IMAGE_DLLCHAR_NX_COMPAT | IMAGE_DLLCHAR_TS_AWARE

// ---- Data Directory Indices (0..15) ----
IMAGE_DIR_EXPORT         = 0
IMAGE_DIR_IMPORT         = 1
IMAGE_DIR_RESOURCE       = 2
IMAGE_DIR_EXCEPTION      = 3
IMAGE_DIR_SECURITY       = 4   // Note: virtual_address is a FILE OFFSET, not an RVA
IMAGE_DIR_BASERELOC      = 5
IMAGE_DIR_DEBUG          = 6
IMAGE_DIR_ARCHITECTURE   = 7
IMAGE_DIR_GLOBALPTR      = 8
IMAGE_DIR_TLS            = 9
IMAGE_DIR_LOAD_CONFIG    = 10
IMAGE_DIR_BOUND_IMPORT   = 11
IMAGE_DIR_IAT            = 12
IMAGE_DIR_DELAY_IMPORT   = 13
IMAGE_DIR_CLR_RUNTIME    = 14
IMAGE_DIR_RESERVED       = 15
IMAGE_NUMBEROF_DIR_ENTRIES = 16

// ---- Base Relocation Types (high 4 bits of 16-bit entry) ----
IMAGE_REL_BASED_ABSOLUTE = 0   // padding / no-op
IMAGE_REL_BASED_HIGH     = 1
IMAGE_REL_BASED_LOW      = 2
IMAGE_REL_BASED_HIGHLOW  = 3   // 32-bit relocation
IMAGE_REL_BASED_DIR64    = 10  // 64-bit absolute VA relocation (PE32+)

// ---- Section Characteristics ----
IMAGE_SCN_CNT_CODE               = 0x00000020
IMAGE_SCN_CNT_INITIALIZED_DATA   = 0x00000040
IMAGE_SCN_CNT_UNINITIALIZED_DATA = 0x00000080
IMAGE_SCN_MEM_DISCARDABLE        = 0x02000000
IMAGE_SCN_MEM_NOT_CACHED         = 0x04000000
IMAGE_SCN_MEM_NOT_PAGED          = 0x08000000
IMAGE_SCN_MEM_SHARED             = 0x10000000
IMAGE_SCN_MEM_EXECUTE            = 0x20000000
IMAGE_SCN_MEM_READ               = 0x40000000
IMAGE_SCN_MEM_WRITE              = 0x80000000

// Common section flag combinations
SCN_TEXT  = IMAGE_SCN_CNT_CODE | IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_MEM_READ
SCN_RDATA = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ
SCN_DATA  = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ | IMAGE_SCN_MEM_WRITE
SCN_BSS   = IMAGE_SCN_CNT_UNINITIALIZED_DATA | IMAGE_SCN_MEM_READ | IMAGE_SCN_MEM_WRITE
SCN_RELOC = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ | IMAGE_SCN_MEM_DISCARDABLE
SCN_PDATA = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ
SCN_EDATA = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ
SCN_RSRC  = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ

// Default alignments & preferred bases
PE_SECT_ALIGN = 0x1000
PE_FILE_ALIGN = 0x200
PE_IMAGE_BASE = 0x140000000
PE_DLL_BASE   = 0x180000000

// ---- Struct Layouts (byte-verified against Windows PE/COFF spec) ----

struct ImageDosHeader
    e_magic:    u16
    e_cblp:     u16
    e_cp:       u16
    e_crlc:     u16
    e_cparhdr:  u16
    e_minalloc: u16
    e_maxalloc: u16
    e_ss:       u16
    e_sp:       u16
    e_csum:     u16
    e_ip:       u16
    e_cs:       u16
    e_lfarlc:   u16
    e_ovno:     u16
    e_res0:     u64
    e_oemid:    u16
    e_oeminfo:  u16
    e_res2_0:   u64
    e_res2_1:   u64
    e_res2_2:   u32
    e_lfanew:   u32
end
assert ImageDosHeader.SIZE == 64
assert ImageDosHeader.e_lfanew == 60

struct ImageFileHeader
    machine:            u16
    num_sections:       u16
    timestamp:          u32
    ptr_symtab:         u32
    num_syms:           u32
    size_opt_header:    u16
    characteristics:    u16
end
assert ImageFileHeader.SIZE == 20

struct ImageDataDirectory
    virtual_address: u32
    size:            u32
end
assert ImageDataDirectory.SIZE == 8

struct ImageSectionHeader
    name:         u64
    virtual_size: u32
    virtual_addr: u32
    raw_size:     u32
    raw_ptr:      u32
    reloc_ptr:    u32
    linenum_ptr:  u32
    num_relocs:   u16
    num_linenums: u16
    flags:        u32
end
assert ImageSectionHeader.SIZE == 40

struct ImageImportDescriptor
    orig_first_thunk: u32
    timestamp:        u32
    forwarder_chain:  u32
    name_rva:         u32
    first_thunk:      u32
end
assert ImageImportDescriptor.SIZE == 20

IMAGE_OPT_HDR64_SIZE = 240

struct ImageOptionalHeader64
    magic:                 u16
    major_linker_ver:      u8
    minor_linker_ver:      u8
    size_of_code:          u32
    size_of_init_data:     u32
    size_of_uninit_data:   u32
    addr_of_entry_point:   u32
    base_of_code:          u32
    image_base:            u64
    section_alignment:     u32
    file_alignment:        u32
    major_os_ver:          u16
    minor_os_ver:          u16
    major_image_ver:       u16
    minor_image_ver:       u16
    major_subsys_ver:      u16
    minor_subsys_ver:      u16
    win32_ver_val:         u32
    size_of_image:         u32
    size_of_headers:       u32
    checksum:              u32
    subsystem:             u16
    dll_characteristics:   u16
    size_of_stack_reserve: u64
    size_of_stack_commit:  u64
    size_of_heap_reserve:  u64
    size_of_heap_commit:   u64
    loader_flags:          u32
    num_rva_and_sizes:     u32
    data_dirs:             u8[128]
end
assert ImageOptionalHeader64.SIZE == IMAGE_OPT_HDR64_SIZE
assert ImageOptionalHeader64.image_base == 24
assert ImageOptionalHeader64.size_of_image == 56
assert ImageOptionalHeader64.checksum == 64
assert ImageOptionalHeader64.subsystem == 68
assert ImageOptionalHeader64.dll_characteristics == 70
assert ImageOptionalHeader64.num_rva_and_sizes == 108
assert ImageOptionalHeader64.data_dirs == 112

struct ImageExportDirectory
    characteristics:       u32
    timestamp:             u32
    major_ver:             u16
    minor_ver:             u16
    name_rva:              u32
    ordinal_base:          u32
    num_functions:         u32
    num_names:             u32
    addr_of_functions:     u32
    addr_of_names:         u32
    addr_of_name_ordinals: u32
end
assert ImageExportDirectory.SIZE == 40
assert ImageExportDirectory.addr_of_functions == 28

struct ImageBaseRelocation
    virtual_addr:  u32
    size_of_block: u32
end
assert ImageBaseRelocation.SIZE == 8

// AMD64 .pdata RUNTIME_FUNCTION entry (12 bytes)
struct ImageRuntimeFunctionAmd64
    begin_addr:       u32
    end_addr:         u32
    unwind_info_addr: u32
end
assert ImageRuntimeFunctionAmd64.SIZE == 12

// ARM64 .pdata IMAGE_ARM64_RUNTIME_FUNCTION_ENTRY (8 bytes)
struct ImageRuntimeFunctionArm64
    begin_addr:  u32
    unwind_data: u32
end
assert ImageRuntimeFunctionArm64.SIZE == 8

struct ImageTlsDirectory64
    start_addr_raw:    u64
    end_addr_raw:      u64
    addr_of_index:     u64
    addr_of_callbacks: u64
    size_of_zero_fill: u32
    characteristics:   u32
end
assert ImageTlsDirectory64.SIZE == 40

struct ImageDebugDirectory
    characteristics: u32
    timestamp:       u32
    major_ver:       u16
    minor_ver:       u16
    debug_type:      u32
    size_of_data:    u32
    addr_of_raw:     u32
    ptr_to_raw:      u32
end
assert ImageDebugDirectory.SIZE == 28

struct ImageResourceDirectory
    characteristics: u32
    timestamp:       u32
    major_ver:       u16
    minor_ver:       u16
    num_named:       u16
    num_id:          u16
end
assert ImageResourceDirectory.SIZE == 16

struct ImageResourceDirectoryEntry
    name_or_id:    u32
    offset_to_data: u32
end
assert ImageResourceDirectoryEntry.SIZE == 8

struct ImageResourceDataEntry
    offset_to_data: u32
    size:           u32
    code_page:      u32
    reserved:       u32
end
assert ImageResourceDataEntry.SIZE == 16
