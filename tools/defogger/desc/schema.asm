// tools/defogger/desc/schema.asm — Layer 0: KHD v1 Binary Hardware Description Schema
// Zero dependencies, 0 bytes emitted on import.
// All offsets in KHD binary images are u32 byte offsets relative to image base (zero host pointers).

// ---- Header Magic & Version ----
KHD_MAGIC              = 0x3144484b    // "KHD1" little-endian
KHD_VER_MAJOR          = 1
KHD_VER_MINOR          = 0

// ---- Header Flags ----
KHD_FLAG_REGS_SORTED    = 1 << 0
KHD_FLAG_OPCODES_SORTED = 1 << 1
KHD_FLAG_ENUMS_SORTED   = 1 << 2

// ---- Directory Section Kinds ----
KHD_KIND_DEVICE         = 1
KHD_KIND_SPACE          = 2
KHD_KIND_REG            = 3
KHD_KIND_FIELD          = 4
KHD_KIND_ENUM           = 5
KHD_KIND_PKT_FAMILY     = 6
KHD_KIND_PKT_OPCODE     = 7
KHD_KIND_PKT_FIELD      = 8
KHD_KIND_PROTOCOL       = 9

// ---- Validation Error Codes ----
KHD_OK                  = 0
KHD_ERR_NULL            = 1
KHD_ERR_TOO_SMALL       = 2
KHD_ERR_BAD_MAGIC       = 3
KHD_ERR_BAD_VERSION     = 4
KHD_ERR_BAD_SIZE        = 5
KHD_ERR_BAD_STRTAB      = 6
KHD_ERR_BAD_DIR         = 7
KHD_ERR_BAD_ENTRY_SIZE  = 8
KHD_ERR_BAD_SECTION     = 9
KHD_ERR_UNSORTED_REGS   = 10
KHD_ERR_UNSORTED_OPS    = 11
KHD_ERR_BAD_SLICE       = 12

// ---- Vendor IDs ----
KHD_VENDOR_AMD          = 0x1002
KHD_VENDOR_QCOM         = 0x5143

// ---- Generation Bitmasks ----
KHD_GEN_ALL             = 0xffffffff
// AMD RDNA generations
KHD_GEN_AMD_GFX103      = 1 << 0        // RDNA2 (gfx1032 Navi 22, gfx1036 Raphael)
KHD_GEN_AMD_GFX11       = 1 << 1        // RDNA3 (gfx1100 Navi 31, etc.)
// Adreno generations
KHD_GEN_ADRENO_A7XX     = 1 << 0        // Adreno 7xx (a730/a740/a750)

// ---- Address Space IDs ----
// AMD spaces (byte-addressed, unit=1)
KHD_SPACE_AMD_MMIO      = 1
KHD_SPACE_AMD_SH        = 2             // base 0x0000b000
KHD_SPACE_AMD_CONTEXT   = 3             // base 0x00028000
KHD_SPACE_AMD_UCONFIG   = 4             // base 0x00030000
// Adreno space (dword-addressed, unit=4)
KHD_SPACE_ADRENO_REG    = 10            // dword register index

// ---- Address Space Flags ----
KHD_SPACE_F_READ_SAFE     = 1 << 0
KHD_SPACE_F_LITTLE_ENDIAN = 1 << 1
KHD_SPACE_F_PRIVILEGED    = 1 << 2

// ---- Register Access & Side-Effect Flags ----
KHD_REG_R               = 1 << 0        // Readable
KHD_REG_W               = 1 << 1        // Writable
KHD_REG_RC              = 1 << 2        // Read-Clear
KHD_REG_W1C             = 1 << 3        // Write-1-to-Clear
KHD_REG_READ_EFFECT     = 1 << 4        // Reading triggers hardware side effect
KHD_REG_READ_SAFE       = 1 << 5        // Verified safe to read passively
KHD_REG_RESET_KNOWN     = 1 << 6        // reset_val is documented

// ---- Register Field Flags ----
KHD_FLD_SIGNED          = 1 << 0
KHD_FLD_HEX             = 1 << 1
KHD_FLD_RESERVED        = 1 << 2
KHD_FLD_UNIT_BYTES      = 1 << 3
KHD_FLD_UNIT_DWORDS     = 1 << 4
KHD_FLD_UNIT_SHIFT8     = 1 << 5

// ---- Packet Family IDs ----
KHD_FAM_AMD_TYPE3       = 1
KHD_FAM_AMD_TYPE2       = 2
KHD_FAM_AMD_TYPE0       = 3
KHD_FAM_ADRENO_TYPE4    = 4
KHD_FAM_ADRENO_TYPE7    = 5

// ---- Packet Family Flags ----
KHD_PKTF_PARITY_ODD     = 1 << 0        // Adreno odd parity on count + reg/opcode
KHD_PKTF_AMD_NOP_3FFF   = 1 << 1        // AMD 0xffff1000 header-only NOP exception
KHD_PKTF_REG_WRITE_HDR  = 1 << 2        // Header encodes target register (Type-0 / Type-4)
KHD_PKTF_HEADER_ONLY    = 1 << 3        // Zero payload dwords (AMD Type-2 filler)

// ---- Packet Opcode Semantic Flags ----
KHD_OPF_REG_WRITE       = 1 << 0        // Writes consecutive registers in reg_space_id
KHD_OPF_NESTED_IB       = 1 << 1        // References an Indirect Buffer (VA + size)
KHD_OPF_NOP             = 1 << 2        // No-op / padding packet
KHD_OPF_BARRIER         = 1 << 3        // Sync / cache / memory barrier
KHD_OPF_DRAW            = 1 << 4        // Graphics draw command
KHD_OPF_DISPATCH        = 1 << 5        // Compute dispatch command
KHD_OPF_REG_INDEXED     = 1 << 6        // SET_*_REG_INDEX (index in upper bits of reg_off)
KHD_OPF_IB_CHAIN        = 1 << 7        // IB chain variant

// ---- Packet Body Field Flags ----
KHD_PFLD_HEX            = 1 << 0
KHD_PFLD_SIGNED         = 1 << 1
KHD_PFLD_REPEAT         = 1 << 2        // Repeating dword from word_idx to end of payload
KHD_PFLD_ADDR_LO        = 1 << 3
KHD_PFLD_ADDR_HI        = 1 << 4
KHD_PFLD_REG_OFFSET     = 1 << 5
KHD_PFLD_ENUM           = 1 << 6
KHD_PFLD_FLAG_BIT       = 1 << 7

// ---- Protocol Edge Flags & Step Status ----
KHD_PROTO_F_ALLOW_REPEAT = 1 << 0       // Allow repeated packet in to_state (self-loop)

KHD_PROTO_UNCONSTRAINED  = 0
KHD_PROTO_OK             = 1
KHD_PROTO_VIOLATION      = -1

// ============================================================================
// Binary Table Structures (all sizes are multiples of 8 bytes)
// ============================================================================

struct KhdHeader
    magic:      u32     // +0  KHD_MAGIC ("KHD1")
    ver_major:  u16     // +4  KHD_VER_MAJOR (1)
    ver_minor:  u16     // +6  KHD_VER_MINOR (0)
    total_size: u32     // +8  total image size in bytes
    flags:      u32     // +12 KHD_FLAG_*
    dir_count:  u32     // +16 number of KhdDirEntry records
    dir_off:    u32     // +20 offset to KhdDirEntry[]
    str_off:    u32     // +24 offset to string pool
    str_size:   u32     // +28 byte length of string pool
end
assert KhdHeader.SIZE == 32

struct KhdDirEntry
    kind:       u32     // +0  KHD_KIND_*
    count:      u32     // +4  number of records
    offset:     u32     // +8  byte offset from image base
    entry_size: u32     // +12 record size in bytes
end
assert KhdDirEntry.SIZE == 16

struct KhdDevice
    name_off:       u32 // +0
    vendor_id:      u32 // +4
    device_id:      u32 // +8
    gen_mask:       u32 // +12
    default_family: u16 // +16
    default_space:  u16 // +18
    provenance_off: u32 // +20
    desc_ver:       u32 // +24
    flags:          u32 // +28
end
assert KhdDevice.SIZE == 32

struct KhdSpace
    space_id:   u32     // +0
    name_off:   u32     // +4
    base_addr:  u64     // +8
    addr_unit:  u16     // +16  1=bytes (AMD), 4=dwords (Adreno)
    word_bits:  u16     // +18  32
    flags:      u32     // +20  KHD_SPACE_F_*
end
assert KhdSpace.SIZE == 24

struct KhdReg
    space_id:     u32   // +0
    width_bits:   u16   // +4
    access_flags: u16   // +6   KHD_REG_*
    offset:       u64   // +8   register offset in space units
    name_off:     u32   // +16
    gen_mask:     u32   // +20
    field_off:    u32   // +24  offset to KhdField[] (or 0)
    field_count:  u32   // +28
    reset_val:    u64   // +32
end
assert KhdReg.SIZE == 40

struct KhdField
    name_off:   u32     // +0
    lsb:        u8      // +4
    width:      u8      // +5   1..64
    flags:      u16     // +6   KHD_FLD_*
    gen_mask:   u32     // +8
    enum_off:   u32     // +12  offset to KhdEnum[] (or 0)
    enum_count: u32     // +16
    reserved:   u32     // +20
end
assert KhdField.SIZE == 24

struct KhdEnum
    value:      u64     // +0
    name_off:   u32     // +8
    gen_mask:   u32     // +12
end
assert KhdEnum.SIZE == 16

struct KhdPktFamily
    family_id:       u32 // +0
    name_off:        u32 // +4
    hdr_mask:        u32 // +8
    hdr_val:         u32 // +12
    count_lsb:       u8  // +16
    count_width:     u8  // +17
    count_bias:      i8  // +18  +1 for AMD Type-3/Type-0, 0 for Adreno Type-4/Type-7
    opcode_lsb:      u8  // +19
    opcode_width:    u8  // +20
    flags:           u8  // +21  KHD_PKTF_*
    default_space:   u16 // +22
    special_nop_val: u32 // +24
    gen_mask:        u32 // +28
end
assert KhdPktFamily.SIZE == 32

struct KhdPktOpcode
    family_id:      u32 // +0
    opcode:         u32 // +4
    name_off:       u32 // +8
    gen_mask:       u32 // +12
    min_payload:    u16 // +16
    max_payload:    u16 // +18  0xffff = unbounded
    flags:          u32 // +20  KHD_OPF_*
    reg_space_id:   u16 // +24
    ib_addr_lo_word: u8 // +26
    ib_addr_hi_word: u8 // +27
    ib_size_word:    u8 // +28
    ib_size_bits:    u8 // +29
    reg_off_word:    u8 // +30
    reg_data_word:   u8 // +31
    field_off:      u32 // +32  offset to KhdPktField[] (or 0)
    field_count:    u32 // +36
end
assert KhdPktOpcode.SIZE == 40

struct KhdPktField
    name_off:   u32     // +0
    word_idx:   u8      // +4   0-based payload dword index
    lsb:        u8      // +5
    width:      u8      // +6   1..32
    flags:      u8      // +7   KHD_PFLD_*
    gen_mask:   u32     // +8
    enum_off:   u32     // +12
    enum_count: u32     // +16
    reserved:   u32     // +20
end
assert KhdPktField.SIZE == 24

struct KhdProtocol
    name_off:   u32     // +0
    family_id:  u32     // +4
    from_state: u16     // +8
    to_state:   u16     // +10
    opcode:     u32     // +12
    gen_mask:   u32     // +16
    flags:      u32     // +20
end
assert KhdProtocol.SIZE == 24
