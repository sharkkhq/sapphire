// tools/defogger/trace/format.asm — Layer 0: KTR v1 & KIDX v1 on-disk structures and constants
// Emits 0 bytes on import. Specification: docs/defogger/ktr-format.md
// Dependencies: none (genuinely freestanding)

// ---- Magic Numbers (little-endian ASCII) ----
KTR_FILE_MAGIC    = 0x3152544b  // "KTR1"
KTR_CHUNK_MAGIC   = 0x4352544b  // "KTRC"
KTR_TRAILER_MAGIC = 0x4552544b  // "KTRE"
KIDX_FILE_MAGIC   = 0x5844494b  // "KIDX"

KTR_VERSION_MAJOR = 1
KTR_VERSION_MINOR = 2
KIDX_VERSION_V1   = 1
KIDX_VERSION      = 2

// ---- Chunk Kinds ----
KTR_CHUNK_MANIFEST      = 1
KTR_CHUNK_DESCRIPTIONS  = 2
KTR_CHUNK_ENTITIES      = 3
KTR_CHUNK_STRINGS       = 4
KTR_CHUNK_CODE          = 5
KTR_CHUNK_PROVENANCE    = 6
KTR_CHUNK_EVENT_COLUMNS = 7
KTR_CHUNK_BLOB          = 8
KTR_CHUNK_PAGE_IMAGE    = 9
KTR_CHUNK_REG_IMAGE     = 10
KTR_CHUNK_NONDET_INPUT  = 11
KTR_CHUNK_LOCAL_INDEX   = 12
KTR_CHUNK_SUMMARY       = 13
KTR_CHUNK_COMMIT_DIR    = 14
KTR_CHUNK_END           = 15
KTR_CHUNK_CLOCK_CAL     = 16
KTR_CHUNK_LOSS          = 17
KTR_CHUNK_SNAPSHOT      = 18

// ---- Codecs ----
KTR_CODEC_RAW          = 0
KTR_CODEC_RLE          = 1
KTR_CODEC_VARINT_DELTA = 2
KTR_CODEC_COLUMNAR     = 3
KTR_CODEC_LZ4          = 4

// ---- Columnar Batch Flags ----
KTR_BATCH_HAS_SKIP          = 0x0001
KTR_BATCH_HAS_SKIP_META     = 0x0002
KTR_BATCH_BLOCK_INTERLEAVED = 0x0004
KTR_DEFAULT_SKIP_STRIDE     = 128

// ---- Chunk Flags ----
KTR_CFLAG_HAS_TRAILER   = 0x0001
KTR_CFLAG_OPTIONAL_SKIP = 0x0002
KTR_CFLAG_DICT_RESET    = 0x0004

// ---- Column IDs for KTR_CHUNK_EVENT_COLUMNS ----
KTR_COL_KIND       = 0
KTR_COL_EVIDENCE   = 1
KTR_COL_SEQ        = 2
KTR_COL_TICK       = 3
KTR_COL_ACTOR_ID   = 4
KTR_COL_ADDR_SPACE = 5
KTR_COL_PC         = 6
KTR_COL_ADDR       = 7
KTR_COL_VALUE      = 8
KTR_COL_AUX        = 9
KTR_NUM_COLS       = 10

// ---- Error Codes (0 = OK, negative = error) ----
KTR_OK              = 0
KTR_ERR_IO          = -1
KTR_ERR_BAD_MAGIC   = -2
KTR_ERR_BAD_VERSION = -3
KTR_ERR_BAD_CRC     = -4
KTR_ERR_TRUNCATED   = -5
KTR_ERR_BAD_CODEC   = -6
KTR_ERR_BUF_SMALL   = -7
KTR_ERR_NOT_FOUND   = -8
KTR_ERR_INVALID     = -9
KTR_ERR_EOF         = -10

// ---- KTR File Header (128 bytes) ----
struct KtrFileHeader
    magic:           u32
    version_major:   u16
    version_minor:   u16
    header_bytes:    u32
    compat_flags:    u32
    schema_version:  u32
    default_codec:   u32
    session_id_lo:   u64
    session_id_hi:   u64
    manifest_offset: u64
    chunk_target:    u32
    header_crc32c:   u32
    reserved:        u8[72]
end
assert KtrFileHeader.SIZE == 128
assert KtrFileHeader.header_crc32c == 52

// ---- KTR Chunk Header (96 bytes) ----
struct KtrChunkHeader
    magic:          u32
    header_bytes:   u16
    kind:           u16
    codec:          u16
    flags:          u16
    schema_id:      u32
    source_id:      u32
    clock_id:       u32
    clock_epoch:    u32
    item_count:     u32
    first_seq:      u64
    last_seq:       u64
    tick_min:       u64
    tick_max:       u64
    stored_bytes:   u64
    raw_bytes:      u64
    payload_crc32c: u32
    header_crc32c:  u32
    chunk_id:       u64
end
assert KtrChunkHeader.SIZE == 96
assert KtrChunkHeader.payload_crc32c == 80
assert KtrChunkHeader.header_crc32c == 84
assert KtrChunkHeader.chunk_id == 88

// ---- KTR Chunk Trailer (24 bytes) ----
struct KtrChunkTrailer
    trailer_magic:     u32
    payload_crc32c:    u32
    chunk_id:          u64
    total_chunk_bytes: u64
end
assert KtrChunkTrailer.SIZE == 24

// ---- Columnar Batch Header (16 bytes) + Column Descriptor (16 bytes) + Skip Entry (64 bytes) ----
struct KtrColBatchHdr
    num_events:     u32
    num_cols:       u16
    restart_stride: u16
    flags:          u32
    skip_count:     u32
end
assert KtrColBatchHdr.SIZE == 16

struct KtrColDesc
    col_id:           u16
    col_codec:        u16
    col_offset:       u32
    col_stored_bytes: u32
    col_raw_bytes:    u32
end
assert KtrColDesc.SIZE == 16

struct KtrColSkipEntry
    first_seq:   u64
    first_tick:  u64
    col_off:     u32[10]
    kind_mask:   u32
    write_bloom: u32
end
assert KtrColSkipEntry.SIZE == 64
assert KtrColSkipEntry.col_off == 16
assert KtrColSkipEntry.kind_mask == 56
assert KtrColSkipEntry.write_bloom == 60

// ---- KIDX Sidecar Index Header (96 bytes) ----
struct KidxHeader
    magic:           u32
    version:         u16
    header_bytes:    u16
    ktr_file_size:   u64
    ktr_header_crc:  u32
    chunk_count:     u32
    total_events:    u64
    tick_min:        u64
    tick_max:        u64
    chunk_dir_off:   u64
    pc_post_off:     u64
    pc_post_count:   u32
    addr_post_count: u32
    addr_post_off:   u64
    lod_dir_off:     u64
    lod_level_count: u32
    header_crc32c:   u32
end
assert KidxHeader.SIZE == 96
assert KidxHeader.header_crc32c == 92

// ---- KIDX Chunk Directory Entry (64 bytes) ----
struct KidxChunkEntry
    chunk_id:    u64
    file_offset: u64
    first_seq:   u64
    last_seq:    u64
    tick_min:    u64
    tick_max:    u64
    item_count:  u32
    source_id:   u32
    kind_mask:   u32
    chunk_kind:  u16
    codec:       u16
end
assert KidxChunkEntry.SIZE == 64

// ---- KIDX Posting Entry (16 bytes) ----
KIDX_POST_WRITE = 1

struct KidxPosting
    key:      u64
    chunk_id: u32
    flags:    u32
end
assert KidxPosting.SIZE == 16

// ---- KIDX LOD Level Descriptor (24 bytes) ----
struct KidxLodLevel
    bucket_dt:    u64
    bucket_count: u32
    reserved:     u32
    buckets_off:  u64
end
assert KidxLodLevel.SIZE == 24

// ---- KIDX LOD Bucket (64 bytes) ----
struct KidxLodBucket
    t_start:        u64
    total_count:    u64
    min_val:        u64
    max_val:        u64
    loss_count:     u32
    first_chunk_id: u32
    kind_counts:    u32[6]
end
assert KidxLodBucket.SIZE == 64
