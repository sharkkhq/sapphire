// Kyogre Standard Library — Layer 0: Windows PE32+ (ARM64 / x86-64) Binary Format Spec
// Emits 0 bytes on import. Zero dependencies.

// ---- Magic & Machine Constants ----
IMAGE_DOS_SIGNATURE    = 0x5A4D       // "MZ"
IMAGE_NT_SIGNATURE     = 0x00004550   // "PE\0\0"
IMAGE_NT_OPTIONAL_PE32P = 0x020B      // PE32+ (64-bit)

IMAGE_FILE_MACHINE_AMD64 = 0x8664
IMAGE_FILE_MACHINE_ARM64 = 0xAA64

// ---- COFF File Characteristics ----
IMAGE_FILE_EXECUTABLE_IMAGE    = 0x0002
IMAGE_FILE_LARGE_ADDRESS_AWARE = 0x0020
IMAGE_FILE_DLL                 = 0x2000

// ---- Subsystems ----
IMAGE_SUBSYSTEM_WINDOWS_GUI = 2
IMAGE_SUBSYSTEM_WINDOWS_CUI = 3

// ---- DLL Characteristics ----
IMAGE_DLLCHAR_HIGH_ENTROPY_VA = 0x0020
IMAGE_DLLCHAR_DYNAMIC_BASE    = 0x0040
IMAGE_DLLCHAR_NX_COMPAT       = 0x0100
IMAGE_DLLCHAR_TS_AWARE        = 0x8000

// ---- Data Directory Indices ----
IMAGE_DIR_EXPORT      = 0
IMAGE_DIR_IMPORT      = 1
IMAGE_DIR_RESOURCE    = 2
IMAGE_DIR_EXCEPTION   = 3
IMAGE_DIR_BASERELOC   = 5
IMAGE_DIR_IAT         = 12

// ---- Section Characteristics ----
IMAGE_SCN_CNT_CODE               = 0x00000020
IMAGE_SCN_CNT_INITIALIZED_DATA   = 0x00000040
IMAGE_SCN_CNT_UNINITIALIZED_DATA = 0x00000080
IMAGE_SCN_MEM_EXECUTE            = 0x20000000
IMAGE_SCN_MEM_READ               = 0x40000000
IMAGE_SCN_MEM_WRITE              = 0x80000000

// Common section flag combinations
SCN_TEXT  = IMAGE_SCN_CNT_CODE | IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_MEM_READ
SCN_RDATA = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ
SCN_DATA  = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ | IMAGE_SCN_MEM_WRITE
SCN_BSS   = IMAGE_SCN_CNT_UNINITIALIZED_DATA | IMAGE_SCN_MEM_READ | IMAGE_SCN_MEM_WRITE

// Default alignments
PE_SECT_ALIGN = 0x1000
PE_FILE_ALIGN = 0x200
PE_IMAGE_BASE = 0x140000000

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
