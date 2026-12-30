# Sapphire Pack Binary Specification (`SPK1` & `SIDX`)

Use `.pack` for new archives. `pack.has_extension(path, len)` accepts `.pack` and legacy `.spk` case-insensitively in ASCII and requires a nonempty basename. Both extensions use the same `SPK1` magic (`0x314B5053`) and version 1 layout. Always validate the contents independently of the filename.

All multi-byte integers are **little-endian**, naturally aligned (`layout=c`). Reserved fields MUST be zero, and unknown flag bits MUST be rejected with `ERR_INVAL`.

---

## 1. Path Normalization & Hashing

All virtual paths stored in `SPK1` and `SIDX` are canonical UTF-8 relative paths:
- Backslashes `\` (`0x5C`) are converted to `/`.
- ASCII uppercase letters `'A'..'Z'` are lowercased to `'a'..'z'`.
- Paths MUST be non-empty (`1..65535` bytes) and MUST NOT contain:
  - NUL bytes (`0x00`),
  - leading `/`, trailing `/`, or empty segments (`//`),
  - `.` or `..` path segments.
- `path_hash64` is the little-endian `u64` formed from the first 8 bytes of `BLAKE3-256(normalized_path)`.
- Lookups perform a lower-bound `O(log N)` binary search on `path_hash64` followed by a linear collision scan comparing exact UTF-8 bytes in the string pool.

---

## 2. `SPK1` Archive Format (`.pack`)

### 2.1 File Layout

```text
Offset 0x0000 (Page 0 — Isolated Header):
  Header (64 B, magic="SPK1", header_crc32c)
  Zero padding to (1 << page_shift) (4 KiB .. 64 KiB)
Offset payload_off (page-aligned, >= 1 << page_shift):
  Content-Addressed Payload Arena
    - Uncompressed blobs (COMP_NONE; optionally page-aligned for zero-copy mmap)
    - Seekable independent LZ4 / ZSTD / Corphish chunk streams (default 64 KiB chunks)
    - Single-frame seekable Corphish (CRPH) blobs (BLOB_F_SEEKABLE_FRAME, O(1) quantum seek)
Offset meta_off (page-aligned, >= 1 << page_shift, strictly disjoint from payload):
  MetaHeader (64 B, meta_crc32c)
  Entry[dir_count]     (24 B each, sorted ascending by (path_hash64, path))
  BlobEntry[blob_count]   (72 B each, deduplicated by BLAKE3-256)
  ChunkDesc[chunk_count]  (16 B each, per-chunk offsets and CRC32C)
  UTF-8 Path String Pool     (8-byte zero-padded tail)
Optional Trailer (when F_HAS_TAIL_DIGEST is set):
  pack_blake3: [32]u8 = BLAKE3-256(file[0 .. file_bytes - 32))
```

### 2.2 Constants

| Constant | Value | Meaning |
| --- | --- | --- |
| `MAGIC` | `0x314B5053` | `"SPK1"` LE |
| `VERSION` | `1` | Format version |
| `PAGE_SHIFT_MIN..MAX` | `12..16` | Page size `4 KiB..64 KiB` (default `14` = `16 KiB`) |
| `CHUNK_BYTES_MIN..MAX` | `4096..1048576` | Power of 2 (default `65536` = `64 KiB`) |
| `COMP_NONE` | `0` | Contiguous uncompressed payload |
| `COMP_LZ4` | `1` | Independent LZ4 blocks per chunk |
| `COMP_ZSTD` | `2` | Independent ZSTD frames per chunk |
| `COMP_CORPHISH` | `3` | Corphish (`CRPH`) v1.0 frames (chunked, or single-frame seekable with `BLOB_F_SEEKABLE_FRAME`) |
| `F_CONTENT_DEDUP` | `1 << 0` | Deduplicate identical payloads by `BLAKE3-256` |
| `F_MMAP_ALIGNED` | `1 << 1` | Align uncompressed blobs to `1 << page_shift` |
| `F_HAS_TAIL_DIGEST` | `1 << 2` | Trailing 32-byte `BLAKE3-256` over `[0..file_bytes-32)` |
| `F_HAS_EXTERNAL_REFS` | `1 << 3` | Archive may contain `BLOB_F_EXTERNAL` blobs resolved by `BLAKE3-256` across mounted packs |
| `DIR_F_TOMBSTONE` | `1 << 0` | Tombstone entry (`blob_index == 0xFFFFFFFF`) |
| `BLOB_F_PAGE_ALIGNED` | `1 << 0` | `payload_off` is aligned to `1 << page_shift` |
| `BLOB_F_SEEKABLE_FRAME` | `1 << 1` | Single-frame seekable `CRPH` blob (`codec == COMP_CORPHISH`, `chunk_count == 1` with `rel_off == 0` and `desc.stored_bytes == b.stored_bytes` when non-empty; `FLAG_SEEK_TABLE \| FLAG_INDEPENDENT`, or raw fallback if `stored_bytes == logical_bytes`) |
| `BLOB_F_EXTERNAL` | `1 << 2` | External content-addressed reference (`F_HAS_EXTERNAL_REFS` required; `codec == COMP_NONE`, `payload_off == 0`, `stored_bytes == 0`, `first_chunk == 0`, `chunk_count == 0`; `blake3_256` + `logical_bytes` identify the immutable asset in any mounted shared pack) |
| `CORPHISH_DEC_SCRATCH_64K` | `163840` | Corphish codec scratch bytes for `qlog=16` (note: `read_range` requires `align_up(chunk_or_qsize, 8) + codec_scratch` in `req.scratch`) |
| `CORPHISH_DEC_SCRATCH_BYTES` | `294912` | Corphish codec scratch bytes for `qlog=17` (note: `read_range` requires `align_up(chunk_or_qsize, 8) + codec_scratch` in `req.scratch`) |

### 2.3 `Header` (64 Bytes)

| Offset | Field | Type | Description |
| --- | --- | --- | --- |
| `0x00` | `magic` | `u32` | `MAGIC` (`0x314B5053`) |
| `0x04` | `format_version` | `u16` | `1` |
| `0x06` | `page_shift` | `u8` | `12..16` |
| `0x07` | `default_codec` | `u8` | `COMP_*` |
| `0x08` | `flags` | `u32` | `F_*` (unknown bits → `ERR_INVAL`) |
| `0x0C` | `chunk_bytes` | `u32` | Power of 2 in `[4096..1048576]` |
| `0x10` | `meta_off` | `u64` | Page-aligned offset to `MetaHeader` |
| `0x18` | `meta_bytes` | `u64` | Byte span of metadata section (`>= 64`) |
| `0x20` | `payload_off` | `u64` | Page-aligned offset to payload arena |
| `0x28` | `payload_bytes` | `u64` | Byte span of payload arena |
| `0x30` | `file_bytes` | `u64` | Exact total archive length in bytes |
| `0x38` | `dir_count` | `u32` | Number of `Entry` records |
| `0x3C` | `header_crc32c` | `u32` | Castagnoli `CRC32C` over `[0x00..0x3C)` |

### 2.4 `MetaHeader` (64 Bytes)

| Offset | Field | Type | Description |
| --- | --- | --- | --- |
| `0x00` | `dir_off` | `u64` | 8-byte aligned file offset to `Entry[dir_count]` |
| `0x08` | `blobs_off` | `u64` | 8-byte aligned file offset to `BlobEntry[blob_count]` |
| `0x10` | `chunks_off` | `u64` | 8-byte aligned file offset to `ChunkDesc[chunk_count]` |
| `0x18` | `strings_off` | `u64` | 8-byte aligned file offset to UTF-8 string pool |
| `0x20` | `strings_bytes` | `u64` | Exact byte length of string pool |
| `0x28` | `blob_count` | `u32` | Deduplicated blob count |
| `0x2C` | `chunk_count` | `u32` | Total `ChunkDesc` count |
| `0x30` | `pack_tier` | `u16` | Opaque caller-defined priority tier integer |
| `0x32` | `reserved0` | `u16` | Must be `0` |
| `0x34` | `reserved1` | `u32` | Must be `0` |
| `0x38` | `meta_crc32c` | `u32` | `CRC32C` over `[meta_off..meta_off+meta_bytes)` with `[0x38..0x3C) = 0` |
| `0x3C` | `reserved2` | `u32` | Must be `0` |

### 2.5 `Entry` (24 Bytes), `BlobEntry` (72 Bytes) & `ChunkDesc` (16 Bytes)

- **`Entry` (24 B)**:
  - `+0x00` `path_hash64: u64`
  - `+0x08` `path_str_off: u32`
  - `+0x0C` `path_str_len: u16` (`>= 1`)
  - `+0x0E` `asset_magic_kind: u16` (opaque caller-defined kind tag)
  - `+0x10` `blob_index: u32` (`< blob_count`, or `0xFFFFFFFF` if `DIR_F_TOMBSTONE`)
  - `+0x14` `flags: u32` (`DIR_F_*`)
- **`BlobEntry` (72 B)**:
  - `+0x00` `blake3_256: [32]u8` (digest of uncompressed payload)
  - `+0x20` `logical_bytes: u64`
  - `+0x28` `payload_off: u64` (absolute file offset)
  - `+0x30` `stored_bytes: u64`
  - `+0x38` `first_chunk: u32` (`0` if `chunk_count == 0`)
  - `+0x3C` `chunk_count: u32` (`0` for `COMP_NONE` or empty blobs; `1` for non-empty `BLOB_F_SEEKABLE_FRAME` blobs; else `ceil(logical_bytes / chunk_bytes)`)
  - `+0x40` `codec: u8` (`COMP_*`)
  - `+0x41` `flags: u8` (`BLOB_F_*`; `BLOB_F_SEEKABLE_FRAME` is only valid when `codec == COMP_CORPHISH`)
  - `+0x42` `reserved0: u16` (`0`)
  - `+0x44` `reserved1: u32` (`0`)
- **`ChunkDesc` (16 B)**:
  - `+0x00` `rel_off: u64` (byte offset relative to `BlobEntry.payload_off`)
  - `+0x08` `stored_bytes: u32` (if equal to the chunk's logical length, the chunk is stored uncompressed)
  - `+0x0C` `chunk_crc32c: u32` (`CRC32C` of stored chunk bytes)

---

## 3. `SIDX` Multi-Tier Overlay Index Format (`.sidx`)

### 3.1 `SidxHeader` (128 Bytes — Page 0)

| Offset | Field | Type | Description |
| --- | --- | --- | --- |
| `0x00` | `magic` | `u32` | `SIDX_MAGIC` (`0x58444953`, `"SIDX"` LE) |
| `0x04` | `format_version` | `u16` | `1` |
| `0x06` | `page_shift` | `u8` | `12..16` |
| `0x07` | `reserved0` | `u8` | Must be `0` |
| `0x08` | `flags` | `u32` | `SIDX_F_ALLOW_MODS` (`1`), `SIDX_F_VERIFY_PACKS` (`2`) |
| `0x0C` | `pack_count` | `u32` | Number of `SidxPackRef` records |
| `0x10` | `entry_count` | `u64` | Number of merged `SidxEntry` records |
| `0x18` | `packs_off` | `u64` | 8-byte aligned offset `>= (1 << page_shift)` |
| `0x20` | `entries_off` | `u64` | 8-byte aligned offset to `SidxEntry[entry_count]` |
| `0x28` | `strings_off` | `u64` | 8-byte aligned offset to UTF-8 string pool |
| `0x30` | `strings_bytes` | `u64` | Exact byte length of string pool |
| `0x38` | `file_bytes` | `u64` | Exact total `.sidx` length |
| `0x40` | `index_blake3` | `[32]u8` | `BLAKE3-256([0x00..0x40) \|\| [packs_off..file_bytes))` |
| `0x60` | `reserved1` | `[24]u8` | Must be all `0` |
| `0x78` | `header_crc32c` | `u32` | `CRC32C` over `[0x00..0x78)` |
| `0x7C` | `reserved2` | `u32` | Must be `0` |

### 3.2 `SidxPackRef` (64 Bytes) & `SidxEntry` (24 Bytes)

- **`SidxPackRef` (64 B)**:
  - `+0x00` `pack_blake3: [32]u8`
  - `+0x20` `pack_bytes: u64`
  - `+0x28` `path_str_off: u32`
  - `+0x2C` `path_str_len: u32`
  - `+0x30` `priority_tier: u16` (opaque caller-defined tier; higher wins)
  - `+0x32` `sub_order: u16` (tie-breaker within tier; higher wins)
  - `+0x34` `flags: u32` (bit 0 = `SIDX_PACK_F_OPTIONAL`)
  - `+0x38` `reserved0: u64` (`0`)
- **`SidxEntry` (24 B)**:
  - `+0x00` `path_hash64: u64` (sorted ascending)
  - `+0x08` `pack_index: u32` (index into `SidxPackRef[]`)
  - `+0x0C` `dir_index: u32` (direct `Entry` index in winning archive)
  - `+0x10` `path_str_off: u32`
  - `+0x14` `path_str_len: u16`
  - `+0x16` `flags: u16` (`0`)

### 3.3 Overlay Precedence & Tombstones

Packs are sorted deterministically by `(priority_tier ASC, sub_order ASC, filename ASC)` and applied from lowest to highest priority:
- Any entry at the same normalized path in a higher-priority pack shadows lower-priority entries.
- If the winning entry sets `DIR_F_TOMBSTONE`, the path is omitted from `SidxEntry[]`.

---

## 4. Validation & Security Invariants

1. **Snapshot-Before-Validate**: `Header`, `MetaHeader`, `SidxHeader`, and every table record are copied into local memory via `std/mem.copy` before validation, eliminating TOCTOU re-reads and supporting arbitrary unaligned buffers on all architectures.
2. **Overflow-Safe Disjoint Bounds**: All `(off, len)` intervals are checked with subtraction (`off <= limit and len <= limit - off`). Payload and metadata sections (and all metadata sub-tables) must be strictly disjoint.
3. **Fail-Closed Integrity**: Unknown flags or non-zero reserved fields return `ERR_INVAL`. CRC32C, BLAKE3-256, or codec verification failures return `ERR_CORRUPT`.

## 5. Error Codes

| Code | Value | Meaning |
| --- | --- | --- |
| `OK` | `0` | Success |
| `ERR_INVAL` | `-1` | Invalid argument, malformed header/bounds, unknown flags, unsorted directory, invalid path |
| `ERR_CORRUPT` | `-2` | `CRC32C` mismatch, `BLAKE3-256` mismatch, or decompression error |
| `ERR_NOT_FOUND` | `-3` | Path not found (or tombstoned) |
| `ERR_NO_SPACE` | `-4` | Caller output, workspace, or scratch buffer too small |
| `ERR_UNSUPPORTED` | `-5` | Unsupported operation (e.g. `slice_raw` on a compressed blob) |
| `ERR_EXTERNAL` | `-6` | Blob content must be resolved from another mounted pack |

---

## 6. Canonical Sapphire Modules & Pay-For-What-You-Use Regions

Import `std/storage/pack.hydro` as `pack` and `std/storage/sidx.hydro` as `sidx`. Both are freestanding and emit zero bytes on import. Emit the required dependency regions alongside these modules.

- `emit_once pack.decode` provides `has_extension`, path normalization and hashing, `validate` (populates a `Reader`), `get_dir` (copies an `Entry`), `get_blob`, `find`, `find_blob_by_blake3`, `slice_raw`, `read_scratch_bytes`, `read_blob_range`, and `read_range`. No builder code is emitted.
- `emit_once pack.encode` includes `pack.decode` and adds the deterministic `Builder` API: `build_init`, `build_add`, `build_add_tombstone`, `build_add_external`, and `build_finish`.
- `emit_once sidx.decode` provides `sidx_validate` and `sidx_find`. It requires `pack.decode`. `emit_once sidx.encode` includes `sidx.decode` and adds `sidx_merge`.
- `emit_once pack.text` and `emit_once sidx.text` each include both regions of their module.

`std/storage/spk.hydro` is a deprecated compatibility shim for legacy names and regions. New callers should import `std/storage/pack.hydro` directly.
