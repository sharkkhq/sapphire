// std/abi/macho64.asm — Layer 0: Mach-O 64-bit Header & Load Command Constants (0 bytes emitted)
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).

module_version 1, 0, 0

// ---- Mach-O 64-bit Magic & CPU Types ----
MH_MAGIC_64          = 0xfeedfacf
CPU_ARCH_ABI64       = 0x01000000
CPU_TYPE_X86_64      = 7  | CPU_ARCH_ABI64   // 0x01000007
CPU_TYPE_ARM64       = 12 | CPU_ARCH_ABI64   // 0x0100000c
CPU_SUBTYPE_ARM64_ALL = 0
CPU_SUBTYPE_X86_64_ALL = 3

// ---- File Types ----
MH_OBJECT            = 0x1
MH_EXECUTE           = 0x2
MH_DYLIB             = 0x6

// ---- Header Flags ----
MH_NOUNDEFS          = 0x00000001
MH_DYLDLINK          = 0x00000004
MH_TWOLEVEL          = 0x00000080
MH_PIE               = 0x00200000

// ---- Load Command IDs ----
LC_REQ_DYLD          = 0x80000000
LC_SYMTAB            = 0x00000002
LC_DYSYMTAB          = 0x0000000b
LC_LOAD_DYLIB        = 0x0000000c
LC_LOAD_DYLINKER     = 0x0000000e
LC_SEGMENT_64        = 0x00000019
LC_UUID              = 0x0000001b
LC_CODE_SIGNATURE    = 0x0000001d
LC_DYLD_INFO_ONLY    = 0x00000022 | LC_REQ_DYLD
LC_MAIN              = 0x00000028 | LC_REQ_DYLD  // 0x80000028
LC_BUILD_VERSION     = 0x00000032
LC_DYLD_CHAINED_FIXUPS = 0x00000034 | LC_REQ_DYLD // 0x80000034

// ---- Chained Fixups Constants (mach-o/fixup-chains.h) ----
DYLD_CHAINED_IMPORT  = 1
DYLD_CHAINED_PTR_64  = 2
DYLD_CHAINED_BIND64  = 0x8000000000000000        // bit 63 = bind
DYLD_CHAINED_NEXT_SHIFT = 51                     // next stride in 4-byte units (2 = 8 bytes)

// ---- VM Protections ----
VM_PROT_NONE         = 0
VM_PROT_READ         = 1
VM_PROT_WRITE        = 2
VM_PROT_EXECUTE      = 4
VM_PROT_RX           = VM_PROT_READ | VM_PROT_EXECUTE
VM_PROT_RW           = VM_PROT_READ | VM_PROT_WRITE

// ---- Section Types & Attributes ----
S_REGULAR                = 0x0
S_ZEROFILL               = 0x1
S_ATTR_PURE_INSTRUCTIONS = 0x80000000
S_ATTR_SOME_INSTRUCTIONS = 0x00000400
S_ATTR_TEXT              = S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS

// ---- Build Version Platforms ----
PLATFORM_MACOS       = 1

// ---- Standard macOS Page & Segment Geometry ----
ARM64_PAGE_SIZE      = 0x4000
X86_64_PAGE_SIZE     = 0x1000
PAGEZERO_SIZE        = 0x100000000
TEXT_VMADDR          = 0x100000000

// ---- Exact Struct Sizes ----
MACH_HEADER_64_SIZE  = 32
SEGMENT_CMD_64_SIZE  = 72
SECTION_64_SIZE      = 80
ENTRY_POINT_CMD_SIZE = 24
DYLD_INFO_CMD_SIZE   = 48
BUILD_VER_CMD_SIZE   = 24
UUID_CMD_SIZE        = 24
