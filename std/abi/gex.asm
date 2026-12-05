// std/abi/gex.asm — Layer 0: GEX1 (Groudon Executable) Wire Format Constants & Structs
// Normative specification: sharkkhq/groudon docs/spec/11-gex-executable-format.md
// Targets: all 6 profiles (sysv_x64, aapcs64, win64_x64, win64_a64, darwin_x64, darwin_a64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).

// ---- Magic & Structural Bounds ----
GEX_MAGIC               = 0x31584547    // "GEX1" (bytes: 'G', 'E', 'X', '1')
GEXF_MAGIC              = 0x46584547    // "GEXF" (optional universal fat envelope)
GEX_ABI_V1              = 0x00010000    // (major=1 << 16) | minor=0
GEX_MAX_SEGS            = 8
GEX_MAX_EXTS            = 8
GEX_MAX_HDR_BYTES       = 448           // 64 + 8*32 + 8*16 (7 cache lines)

// ---- Target CPU Architectures (GexHeader.arch) ----
GEX_ARCH_X64            = 1             // x86_64 (little-endian)
GEX_ARCH_ARM64          = 2             // aarch64 (little-endian)
GEX_ARCH_RV64           = 3             // riscv64 (reserved)

// ---- Image Kinds (GexHeader.kind) ----
GEX_KIND_KERNEL         = 1             // Higher-half kernel loaded by UEFI / direct shim
GEX_KIND_USER           = 2             // Userspace executable loaded by proc_spawn
GEX_KIND_LIB            = 3             // Userspace loadable module

// ---- Image Flags (GexHeader.flags; exactly one of FIXED or PIC must be set) ----
GEX_F_FIXED             = 1 << 0
GEX_F_PIC               = 1 << 1
GEX_F_KNOWN_MASK        = GEX_F_FIXED | GEX_F_PIC

// ---- Stack & TLS Hard Caps ----
GEX_DEFAULT_STACK_BYTES = 1048576       // 1 MiB when stack_bytes == 0
GEX_MAX_STACK_BYTES     = 67108864      // 64 MiB hard cap
GEX_MAX_TLS_BYTES       = 16777216      // 16 MiB hard cap

// ---- Segment Kinds (closed strict-W^X enum; RWX is unrepresentable) ----
SEG_RX                  = 1             // READ | EXEC (immutable code; never relocated)
SEG_RO                  = 2             // READ (immutable rodata; never relocated)
SEG_RO_REL              = 3             // Relocate-once data; locked READ pre-entry
SEG_RW                  = 4             // READ | WRITE (.data + zeroed trailing .bss)

// ---- Segment Flags (GexSegment.flags) ----
SEG_F_HUGE_HINT         = 1 << 0
SEG_F_GUARD_LOW         = 1 << 1
SEG_F_GUARD_HIGH        = 1 << 2
SEG_F_KNOWN_MASK        = SEG_F_HUGE_HINT | SEG_F_GUARD_LOW | SEG_F_GUARD_HIGH

// ---- Extension Flags (GexExt.flags) ----
EXT_F_REQUIRED          = 1 << 0        // Loader MUST return GEX_ERR_UNSUPPORTED if tag unknown
EXT_F_MAPPED            = 1 << 1        // Payload lies inside a SEG_RO file slice (else unmapped tail)
EXT_F_KNOWN_MASK        = EXT_F_REQUIRED | EXT_F_MAPPED

// ---- Standard Extension Tags (raw u32 LE; sorted ascending by raw u32 value!) ----
// Wire sort order: ISA0 < DBG0 < SIG0 < REL0 < SYM0 < CAP0 < TLS0 < UNW0
GEX_EXT_ISA0            = 0x30415349    // "ISA0" == 16 B, unmapped
GEX_EXT_DBG0            = 0x30474244    // "DBG0" <= 4 KiB, unmapped
GEX_EXT_SIG0            = 0x30474953    // "SIG0" <= 4 KiB, unmapped
GEX_EXT_REL0            = 0x304C4552    // "REL0" <= 512 KiB (<= 65536 u64s), unmapped
GEX_EXT_SYM0            = 0x304D5953    // "SYM0" <= 1 MiB, unmapped
GEX_EXT_CAP0            = 0x30504143    // "CAP0" <= 16 KiB, unmapped
GEX_EXT_TLS0            = 0x30534C54    // "TLS0" == 24 B, unmapped
GEX_EXT_UNW0            = 0x30574E55    // "UNW0" <= 1 MiB, mapped (EXT_F_MAPPED)

// Hard per-tag payload size caps
GEX_CAP_CAP0            = 16384
GEX_CAP_DBG0            = 4096
GEX_CAP_ISA0            = 16
GEX_CAP_REL0            = 524288        // 65536 * 8
GEX_CAP_SIG0            = 4096
GEX_CAP_SYM0            = 1048576
GEX_CAP_TLS0            = 24
GEX_CAP_UNW0            = 1048576

// ---- ISA0 Architecture-Qualified Feature Bitmasks ----
GEX_ISA_X64_SSE2        = 1 << 0
GEX_ISA_X64_SSSE3       = 1 << 1
GEX_ISA_X64_SSE42       = 1 << 2
GEX_ISA_X64_POPCNT      = 1 << 3
GEX_ISA_X64_AVX         = 1 << 4
GEX_ISA_X64_AVX2        = 1 << 5
GEX_ISA_X64_FMA3        = 1 << 6
GEX_ISA_X64_BMI1        = 1 << 7
GEX_ISA_X64_BMI2        = 1 << 8
GEX_ISA_X64_AES         = 1 << 9
GEX_ISA_X64_SHA         = 1 << 10
GEX_ISA_X64_AVX512F     = 1 << 11

GEX_ISA_ARM64_ASIMD     = 1 << 0
GEX_ISA_ARM64_LSE       = 1 << 1
GEX_ISA_ARM64_CRC32     = 1 << 2
GEX_ISA_ARM64_AES       = 1 << 3
GEX_ISA_ARM64_SHA2      = 1 << 4
GEX_ISA_ARM64_DOTPROD   = 1 << 5
GEX_ISA_ARM64_FP16      = 1 << 6
GEX_ISA_ARM64_SVE       = 1 << 7
GEX_ISA_ARM64_SVE2      = 1 << 8
GEX_ISA_ARM64_BTI       = 1 << 9
GEX_ISA_ARM64_PAC       = 1 << 10

// ---- SIG0 / DBG0 / UNW0 Constants ----
GEX_HASH_BLAKE3         = 1
GEX_HASH_SHA256         = 2
GEX_SIG_NONE            = 0
GEX_SIG_ED25519         = 1

GEX_DBG_NONE            = 0
GEX_DBG_EXTERNAL_MAP    = 1
GEX_DBG_INLINE_SYMS     = 2

GEX_UNW_FP_CHAIN        = 0
GEX_UNW_FRAMELESS_IMM   = 1

// ---- Canonical Validator Error Codes (Groudon error space) ----
GEX_OK                  = 0
GEX_ERR_INVAL           = -1
GEX_ERR_ACCESS          = -3
GEX_ERR_UNSUPPORTED     = -16

// ---- Tier 1: Core Wire Structures ----

struct GexHeader, layout=c
    magic:         u32          // +0x00  GEX_MAGIC ("GEX1")
    arch:          u8           // +0x04  GEX_ARCH_*
    kind:          u8           // +0x05  GEX_KIND_*
    page_shift:    u8           // +0x06  12, 14, or 16
    seg_count:     u8           // +0x07  1..GEX_MAX_SEGS
    ext_count:     u8           // +0x08  0..GEX_MAX_EXTS
    _pad0:         u8[3]        // +0x09  must be 0
    flags:         u32          // +0x0C  GEX_F_FIXED XOR GEX_F_PIC
    abi_version:   u32          // +0x10  (major << 16) | minor
    stack_bytes:   u32          // +0x14  user stack bytes (0 = default; 0 for KERNEL/LIB)
    image_base:    u64          // +0x18  fixed VA or preferred VA / 0 (page-aligned)
    entry_rva:     u64          // +0x20  entry offset from image_base (in SEG_RX; 0 allowed for LIB)
    image_span:    u64          // +0x28  total page-aligned virtual span (> 0)
    file_bytes:    u64          // +0x30  exact expected file length
    reserved0:     u32          // +0x38  must be 0
    header_crc32c: u32          // +0x3C  CRC32C over [0..64 + seg_count*32 + ext_count*16) with [0x3C..0x40)=0
end
assert GexHeader.SIZE == 64
assert GexHeader.magic == 0x00
assert GexHeader.arch == 0x04
assert GexHeader.kind == 0x05
assert GexHeader.page_shift == 0x06
assert GexHeader.seg_count == 0x07
assert GexHeader.ext_count == 0x08
assert GexHeader.flags == 0x0C
assert GexHeader.abi_version == 0x10
assert GexHeader.stack_bytes == 0x14
assert GexHeader.image_base == 0x18
assert GexHeader.entry_rva == 0x20
assert GexHeader.image_span == 0x28
assert GexHeader.file_bytes == 0x30
assert GexHeader.reserved0 == 0x38
assert GexHeader.header_crc32c == 0x3C

struct GexSegment, layout=c
    vaddr_rva: u64              // +0x00  page-aligned RVA (strictly ascending, disjoint)
    mem_size:  u64              // +0x08  page-aligned virtual size (> 0)
    file_off:  u64              // +0x10  page-aligned file offset (0 iff file_size == 0; >= page_size else)
    file_size: u32              // +0x18  file-backed byte count (<= mem_size)
    kind:      u8               // +0x1C  SEG_RX | SEG_RO | SEG_RO_REL | SEG_RW
    flags:     u8               // +0x1D  SEG_F_*
    _pad:      u16              // +0x1E  must be 0
end
assert GexSegment.SIZE == 32
assert GexSegment.vaddr_rva == 0x00
assert GexSegment.mem_size == 0x08
assert GexSegment.file_off == 0x10
assert GexSegment.file_size == 0x18
assert GexSegment.kind == 0x1C
assert GexSegment.flags == 0x1D
assert GexSegment._pad == 0x1E

// ---- Tier 2: Extension Descriptor & Payloads ----

struct GexExt, layout=c
    tag:      u32               // +0x00  4-byte ASCII tag (strictly ascending u32 LE)
    flags:    u32               // +0x04  EXT_F_*
    file_off: u32               // +0x08  8-byte aligned file offset
    size:     u32               // +0x0C  exact payload length (> 0)
end
assert GexExt.SIZE == 16
assert GexExt.tag == 0x00
assert GexExt.flags == 0x04
assert GexExt.file_off == 0x08
assert GexExt.size == 0x0C

struct GexTlsDesc, layout=c
    template_rva: u64           // +0x00  inside SEG_RO or SEG_RO_REL if file_size > 0, else 0
    file_size:    u32           // +0x08  initialized bytes (<= mem_size)
    mem_size:     u32           // +0x0C  total TLS block bytes (1..GEX_MAX_TLS_BYTES)
    align_shift:  u8            // +0x10  log2 alignment (0..12)
    _pad:         u8[7]         // +0x11  must be 0
end
assert GexTlsDesc.SIZE == 24
assert GexTlsDesc.file_size == 0x08
assert GexTlsDesc.mem_size == 0x0C
assert GexTlsDesc.align_shift == 0x10

struct GexIsaDesc, layout=c
    required_mask: u64          // +0x00
    optional_mask: u64          // +0x08
end
assert GexIsaDesc.SIZE == 16
assert GexIsaDesc.optional_mask == 0x08

struct GexSigHeader, layout=c
    hash_alg:     u16           // +0x00  GEX_HASH_*
    sig_alg:      u16           // +0x02  GEX_SIG_*
    extra_sigs:   u16           // +0x04  0..7
    _pad:         u16           // +0x06  must be 0
    key_id:       u64           // +0x08
    content_hash: u8[32]        // +0x10
    signature:    u8[64]        // +0x30
end
assert GexSigHeader.SIZE == 112
assert GexSigHeader.key_id == 0x08
assert GexSigHeader.content_hash == 0x10
assert GexSigHeader.signature == 0x30

struct GexUnwindEntry, layout=c
    pc_rva: u32                 // +0x00
    len:    u32                 // +0x04
    rule:   u32                 // +0x08
end
assert GexUnwindEntry.SIZE == 12
assert GexUnwindEntry.len == 0x04
assert GexUnwindEntry.rule == 0x08

struct GexDbgHeader, layout=c
    build_id:   u8[32]          // +0x00
    name_len:   u16             // +0x20
    sym_format: u16             // +0x22  GEX_DBG_*
    flags:      u32             // +0x24  must be 0
end
assert GexDbgHeader.SIZE == 40
assert GexDbgHeader.name_len == 0x20
assert GexDbgHeader.sym_format == 0x22
assert GexDbgHeader.flags == 0x24

// ---- Optional Universal Fat Envelope (GEXF, outside GEX1 core) ----

struct GexFatHeader, layout=c
    magic:       u32            // +0x00  GEXF_MAGIC ("GEXF")
    slice_count: u8             // +0x04  1..8
    _pad0:       u8[3]          // +0x05  must be 0
    flags:       u32            // +0x08  must be 0
    crc32c:      u32            // +0x0C  CRC32C over header(crc=0) + GexFatSlice[slice_count]
    _reserved:   u8[48]         // +0x10  must be 0
end
assert GexFatHeader.SIZE == 64
assert GexFatHeader.slice_count == 0x04
assert GexFatHeader.crc32c == 0x0C

struct GexFatSlice, layout=c
    arch:       u8              // +0x00  GEX_ARCH_*
    _pad:       u8[7]           // +0x01  must be 0
    isa_req:    u64             // +0x08
    file_off:   u64             // +0x10  page-aligned offset of embedded GEX1 image
    file_bytes: u64             // +0x18  exact byte length of embedded GEX1 image
end
assert GexFatSlice.SIZE == 32
assert GexFatSlice.isa_req == 0x08
assert GexFatSlice.file_off == 0x10
assert GexFatSlice.file_bytes == 0x18
