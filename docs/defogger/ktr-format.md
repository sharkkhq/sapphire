# KTR v1 Trace Store & KIDX Sidecar Format Specification

Status: **Finalized v1** (implements `docs/defogger/architecture.md` §1.3, §2.1–§2.5, §8.3).
Schema definitions live in `tools/defogger/api/event.asm` and `tools/defogger/trace/format.asm`.

## 1. Design Invariants

1. **Little-endian, fixed-width fields**: no host pointers, no `usize`, no implicit padding.
2. **Deterministic**: identical input sequence + seed produces byte-identical `.ktr` and `.kidx` files, independent of wall-clock timing.
3. **Crash-safe, footer-less streaming**: every chunk is independently self-validating via header CRC32C, payload CRC32C, and a fixed 24-byte commit trailer. A torn write at any byte offset of the last chunk is detected and cleanly truncated on recovery without losing any prior complete chunk.
4. **Honest provenance**: unknown, lost, or unobserved events are recorded explicitly (`EVT_LOSS` / `KTR_CHUNK_LOSS` with `LOSS_COUNT_UNKNOWN` when exact drop count is unknown) and never fabricated.
5. **Rebuildable acceleration**: `.ktr` is the sole authoritative record. `.kidx` is a deterministic, rebuildable sidecar index keyed to the `.ktr` file size and header CRC.
6. **Zero OS dependency in core**: `tools/defogger/trace/` core performs all I/O through a caller-supplied `KtrIoVtable` (`read_at`, `write_append`, `sync`, `size`, `truncate`), enabling bare-metal or in-memory operation. Linux syscall bindings live exclusively in `tools/defogger/trace/linux_io.asm`.

---

## 2. Event Envelope (`tools/defogger/api/event.asm`)

In-memory canonical event record (`KtrEvent`, 64 bytes):

| Offset | Size | Field | Description |
|---:|---:|---|---|
| 0x00 | 2 | `kind` | `EVT_*` event kind enum (0=UNKNOWN, 1=CPU_INSN, 2=BRANCH, 3=MEM_ACCESS, 4=SYSCALL, 5=SIGNAL, 6=INTERRUPT, 7=MMIO, 8=DMA, 9=PCIE_TLP, 10=CMD_PACKET, 11=GPU_WAVE, 12=SYNC, 13=PERF_SAMPLE, 14=ENTITY, 15=CLOCK_CAL, 16=LOSS, 17=SNAPSHOT, 18=DEBUG_ACTION) |
| 0x02 | 2 | `evidence_flags` | `EVID_*` bitmask (`OBSERVED`, `INFERRED`, `SAMPLED`, `ATTEMPTED`, `COMPLETED`, `RETIRED`, `PARTIAL`, `SYNTHETIC`, `MEM_WRITE`, `MEM_ATOMIC`) |
| 0x04 | 4 | `source_id` | Stable capture source ID |
| 0x08 | 8 | `source_seq` | Strictly monotone per-source sequence number; `(source_id, source_seq)` is the event ID |
| 0x10 | 8 | `local_tick` | Raw clock tick in chunk's `(clock_id, clock_epoch)` |
| 0x18 | 4 | `actor_id` | Thread / CPU core / GPU wave / queue ID |
| 0x1C | 4 | `addr_space_id` | Address space ID (`CPU_VIRT=1`, `CPU_PHYS=2`, `GUEST_PHYS=3`, `MMIO_BAR=4`, `GPU_VIRT=5`, `GPU_LDS=6`, `GPU_SCRATCH=7`) |
| 0x20 | 8 | `pc` | Instruction pointer / shader PC / command offset (0 if N/A) |
| 0x28 | 8 | `addr` | Memory / MMIO / DMA address (0 if N/A) |
| 0x30 | 8 | `value` | Primary scalar payload (written value, branch target, syscall number, etc.) |
| 0x38 | 8 | `aux` | Secondary scalar payload (access size in low 32 bits, flags/correlation in high 32 bits) |

---

## 3. KTR v1 On-Disk Format (`.ktr`)

A `.ktr` file consists of a 128-byte `KtrFileHeader` followed by zero or more 8-byte-aligned append-only chunks.

### 3.1 File Header (`KtrFileHeader`, 128 bytes)

| Offset | Size | Field | Value / Description |
|---:|---:|---|---|
| 0x00 | 4 | `magic` | `0x3152544B` (`"KTR1"`) |
| 0x04 | 2 | `version_major` | `1` |
| 0x06 | 2 | `version_minor` | `2` (v1.0/v1.1 backward-readable; v1.1 adds intra-chunk skip table; v1.2 adds per-block `kind_mask`/`write_bloom` and block-interleaved layout) |
| 0x08 | 4 | `header_bytes` | `128` |
| 0x0C | 4 | `compat_flags` | Compatibility feature bitmask (`0` for v1 baseline) |
| 0x10 | 4 | `schema_version` | `1` (`KTR_EVENT_SCHEMA_V1`) |
| 0x14 | 4 | `default_codec` | Default chunk codec (`0..4`) |
| 0x18 | 8 | `session_id_lo` | Lower 64 bits of deterministic session/content ID |
| 0x20 | 8 | `session_id_hi` | Upper 64 bits of deterministic session/content ID |
| 0x28 | 8 | `manifest_offset` | Byte offset of finalized manifest/directory chunk, or `0` when streaming |
| 0x30 | 4 | `chunk_target` | Target events per `EVENT_COLUMNS` chunk |
| 0x34 | 4 | `header_crc32c` | CRC32C (Castagnoli) of all 128 bytes with bytes `[0x34..0x38)` zeroed |
| 0x38 | 72 | `reserved` | Zero-filled |

### 3.2 Chunk Framing (8-byte aligned)

Each chunk on disk has the layout:

```text
[ KtrChunkHeader (96 bytes) ]
[ Stored Payload (stored_bytes) ]
[ Zero Padding ((8 - (stored_bytes & 7)) & 7 bytes) ]
[ KtrChunkTrailer (24 bytes) ]
```

#### `KtrChunkHeader` (96 bytes)

| Offset | Size | Field | Description |
|---:|---:|---|---|
| 0x00 | 4 | `magic` | `0x4352544B` (`"KTRC"`) |
| 0x04 | 2 | `header_bytes` | `96` |
| 0x06 | 2 | `kind` | Chunk kind enum (see §3.3) |
| 0x08 | 2 | `codec` | Payload codec (`0=RAW`, `1=RLE`, `2=VARINT_DELTA`, `3=COLUMNAR_PACKED`, `4=LZ4`) |
| 0x0A | 2 | `flags` | Bit 0: `HAS_TRAILER (1)`, Bit 1: `OPTIONAL_SKIP (2)`, Bit 2: `DICT_RESET (4)` |
| 0x0C | 4 | `schema_id` | `1` (`KTR_EVENT_SCHEMA_V1`) |
| 0x10 | 4 | `source_id` | Source ID for this chunk |
| 0x14 | 4 | `clock_id` | Clock domain ID |
| 0x18 | 4 | `clock_epoch` | Clock epoch |
| 0x1C | 4 | `item_count` | Number of events or records in chunk |
| 0x20 | 8 | `first_seq` | Minimum `source_seq` in chunk |
| 0x28 | 8 | `last_seq` | Maximum `source_seq` in chunk |
| 0x30 | 8 | `tick_min` | Minimum `local_tick` in chunk |
| 0x38 | 8 | `tick_max` | Maximum `local_tick` in chunk |
| 0x40 | 8 | `stored_bytes` | Payload byte length on disk (before alignment padding) |
| 0x48 | 8 | `raw_bytes` | Uncompressed logical payload byte length |
| 0x50 | 4 | `payload_crc32c` | CRC32C of the `stored_bytes` payload |
| 0x54 | 4 | `header_crc32c` | CRC32C of the 96-byte header with `[0x54..0x58)` zeroed |
| 0x58 | 8 | `chunk_id` | Monotone 0-based chunk sequence number |

#### `KtrChunkTrailer` (24 bytes)

| Offset | Size | Field | Description |
|---:|---:|---|---|
| 0x00 | 4 | `trailer_magic` | `0x4552544B` (`"KTRE"`) |
| 0x04 | 4 | `payload_crc32c` | Must equal `KtrChunkHeader.payload_crc32c` |
| 0x08 | 8 | `chunk_id` | Must equal `KtrChunkHeader.chunk_id` |
| 0x10 | 8 | `total_chunk_bytes` | Must equal `96 + align8(stored_bytes) + 24` |

A chunk is accepted **only if** all of the following hold:
1. Header fits in file, `magic == "KTRC"`, `header_bytes == 96`, and `header_crc32c` validates.
2. `total_chunk_bytes = 96 + align8(stored_bytes) + 24` fits in remaining file size.
3. `CRC32C(payload[0..stored_bytes]) == header.payload_crc32c`.
4. Trailer magic is `"KTRE"`, `trailer.payload_crc32c == header.payload_crc32c`, `trailer.chunk_id == header.chunk_id`, and `trailer.total_chunk_bytes == total_chunk_bytes`.

On recovery, scanning stops at the first chunk failing any check; all preceding chunks are intact, and the file may be truncated to the end offset of the last valid chunk.

### 3.3 Chunk Kinds

| ID | Name | Payload |
|---:|---|---|
| 1 | `KTR_CHUNK_MANIFEST` | Session/schema metadata record |
| 2 | `KTR_CHUNK_DESCRIPTIONS` | Hardware / register / ISA descriptors |
| 3 | `KTR_CHUNK_ENTITIES` | Source, clock, actor, address-space table entries |
| 4 | `KTR_CHUNK_STRINGS` | Interned string table |
| 5 | `KTR_CHUNK_CODE` | Captured code/binary image or hash |
| 6 | `KTR_CHUNK_PROVENANCE` | `.defogger` / symbol provenance reference |
| 7 | `KTR_CHUNK_EVENT_COLUMNS` | Columnar batch of `KtrEvent` records (§3.4) |
| 8 | `KTR_CHUNK_BLOB` | Opaque byte-preserving payload blob |
| 9 | `KTR_CHUNK_PAGE_IMAGE` | `KtrSnapshotPageHdr` + full/delta page bytes |
| 10 | `KTR_CHUNK_REG_IMAGE` | `KtrSnapshotRegHdr` + known-mask + register bytes |
| 11 | `KTR_CHUNK_NONDET_INPUT` | Nondeterministic replay input record |
| 12 | `KTR_CHUNK_LOCAL_INDEX` | Optional embedded local index |
| 13 | `KTR_CHUNK_SUMMARY` | Optional summary metadata |
| 14 | `KTR_CHUNK_COMMIT_DIR` | Periodic directory commit checkpoint |
| 15 | `KTR_CHUNK_END` | Optional clean-close marker |
| 16 | `KTR_CHUNK_CLOCK_CAL` | One or more `KtrClockCal` records |
| 17 | `KTR_CHUNK_LOSS` | One or more `KtrLossRecord` records |
| 18 | `KTR_CHUNK_SNAPSHOT` | Composite snapshot manifest |

### 3.4 Per-Chunk Column Batches (`KTR_CHUNK_EVENT_COLUMNS`)

When `codec == KTR_CODEC_RAW (0)`: payload is `item_count * 64` raw packed `KtrEvent` structs.

When `codec == KTR_CODEC_COLUMNAR (3)` (or `RLE=1` / `VARINT_DELTA=2`):
Payload begins with a 16-byte `KtrColBatchHdr` followed by 10 `KtrColDesc` entries (16 bytes each = 160 bytes), an optional v1.1 intra-chunk skip table (`KtrColSkipEntry[skip_count]`, 64 bytes each when `flags & KTR_BATCH_HAS_SKIP`), and concatenated column streams:

```text
KtrColBatchHdr (16 bytes):
  num_events:u32, num_cols:u16 (10), restart_stride:u16 (128),
  flags:u32 (bit 0 = KTR_BATCH_HAS_SKIP, bit 1 = KTR_BATCH_HAS_SKIP_META, bit 2 = KTR_BATCH_BLOCK_INTERLEAVED),
  skip_count:u32

KtrColDesc (16 bytes x 10):
  col_id:u16, col_codec:u16, col_offset:u32, col_stored_bytes:u32, col_raw_bytes:u32

KtrColSkipEntry (64 bytes x skip_count, present when flags & KTR_BATCH_HAS_SKIP):
  first_seq:u64, first_tick:u64, col_off:u32[10], kind_mask:u32, write_bloom:u32
```

When `KTR_BATCH_HAS_SKIP` is set (v1.1/v1.2):
- RLE runs never cross a `restart_stride`-event boundary, and `VARINT_DELTA` restarts with a raw `u64` base value at every `i % restart_stride == 0`.
- When `KTR_BATCH_HAS_SKIP_META` is set (v1.2), each `KtrColSkipEntry` carries a 32-bit `kind_mask` (bit `k` set if event kind `k` occurs in the block) and a 32-bit `write_bloom` (8-byte-word hash bloom filter over memory writes in the block) with zero extra bytes on disk.
- When `KTR_BATCH_BLOCK_INTERLEAVED` is set (v1.2 `KTR_CODEC_COLUMNAR`), all 10 columns of each 128-event skip block are stored contiguously (~2.5 KiB per block); `col_off[c]` stores the offset from batch start in bits `0..30` and a per-block RAW-fallback flag in bit `31`. This allows `seek_time`, `seek_pos`, `find_next`, and `last_write` to complete in ≤2 small `read_at` calls (~1–5 µs p50, ≤9 µs p99 warm even at 1e8 events).
- v1.0 (`flags == 0`) and v1.1 (`flags == KTR_BATCH_HAS_SKIP`) chunks remain fully readable.

| Col ID | Field | Width | Preferred Codec (falls back to RAW if encoded >= raw) |
|---:|---|---:|---|
| 0 | `kind` | u16 | `KTR_CODEC_RLE` |
| 1 | `evidence_flags` | u16 | `KTR_CODEC_RLE` |
| 2 | `source_seq` | u64 | `KTR_CODEC_VARINT_DELTA` |
| 3 | `local_tick` | u64 | `KTR_CODEC_VARINT_DELTA` |
| 4 | `actor_id` | u32 | `KTR_CODEC_RLE` |
| 5 | `addr_space_id` | u32 | `KTR_CODEC_RLE` |
| 6 | `pc` | u64 | `KTR_CODEC_VARINT_DELTA` |
| 7 | `addr` | u64 | `KTR_CODEC_VARINT_DELTA` |
| 8 | `value` | u64 | `KTR_CODEC_VARINT_DELTA` |
| 9 | `aux` | u64 | `KTR_CODEC_VARINT_DELTA` |

Note: `source_id` is stored once in `KtrChunkHeader.source_id` for homogeneous per-source chunks.

#### Pure-Assembly Codecs
- **RAW (`0`)**: packed little-endian values (`u16`, `u32`, or `u64`).
- **RLE (`1`)**: sequence of `(run_len:uleb128, value:u16|u32)` pairs.
- **VARINT_DELTA (`2`)**: first value stored as raw little-endian `u64`, followed by `num_events - 1` zigzag-encoded (`(d << 1) ^ (d >> 63)`) unsigned LEB128 deltas `d = val[i] - val[i-1]`.
- **LZ4 (`4`)**: 4-byte `num_events:u32` followed by a standard deterministic LZ4 block compressing the packed `KtrEvent[num_events]` bytes (`tools/defogger/trace/lz4.asm`, using bounded 8-byte qword copy/match loops with `xor+bsf` match extension while preserving overlapping `< 8`-byte offset copies).

---

## 4. CRC32C

All checksums use CRC32C (Castagnoli, reflected polynomial `0x82F63B78`, initial `0xFFFFFFFF`, final XOR `0xFFFFFFFF`).
Standard check vector: `CRC32C("123456789") == 0xE3069283`.
Implementation (`tools/defogger/trace/crc.asm`) provides both a 256-entry software table (`crc32c_sw`) and an SSE4.2 hardware path (`crc32c_hw`, `CPUID.1:ECX[20]`); both produce bit-identical results. `crc32c_has_hw` caches the CPUID probe in `crc.bss` (`crc32c_hw_state`) so warm `crc32c()` calls avoid repeated `cpuid` instructions.

---

## 5. Rebuildable Sidecar Index Format (`.kidx`)

### 5.1 Header (`KidxHeader`, 96 bytes)

| Offset | Size | Field | Description |
|---:|---:|---|---|
| 0x00 | 4 | `magic` | `0x5844494B` (`"KIDX"`) |
| 0x04 | 2 | `version` | `2` (`1` remains backward-readable) |
| 0x06 | 2 | `header_bytes` | `96` |
| 0x08 | 8 | `ktr_file_size` | Validated `.ktr` byte length at index build time |
| 0x10 | 4 | `ktr_header_crc` | `KtrFileHeader.header_crc32c` of the indexed `.ktr` |
| 0x14 | 4 | `chunk_count` | Number of entries in Chunk Directory |
| 0x18 | 8 | `total_events` | Total indexed events across all `EVENT_COLUMNS` chunks |
| 0x20 | 8 | `tick_min` | Global minimum tick across indexed chunks |
| 0x28 | 8 | `tick_max` | Global maximum tick across indexed chunks |
| 0x30 | 8 | `chunk_dir_off` | File offset of `KidxChunkEntry[chunk_count]` |
| 0x38 | 8 | `pc_post_off` | File offset of sorted `KidxPosting[pc_post_count]` |
| 0x40 | 4 | `pc_post_count` | Number of PC-page chunk postings |
| 0x44 | 4 | `addr_post_count` | Number of address-page write/access postings |
| 0x48 | 8 | `addr_post_off` | File offset of sorted `KidxPosting[addr_post_count]` |
| 0x50 | 8 | `lod_dir_off` | File offset of `KidxLodLevel[lod_level_count]` + `KidxLodBucket` arrays |
| 0x58 | 4 | `lod_level_count` | Number of power-of-2 LOD zoom levels (4x coarsening per level) |
| 0x5C | 4 | `header_crc32c` | CRC32C of header bytes `[0x00..0x5C)` |

### 5.2 Chunk Directory (`KidxChunkEntry`, 64 bytes)

Sorted by `chunk_id` (which is monotone in `first_seq` and `tick_min` per source):
- `chunk_id:u64`, `file_offset:u64`, `first_seq:u64`, `last_seq:u64`, `tick_min:u64`, `tick_max:u64`, `item_count:u32`, `source_id:u32`, `kind_mask:u32` (bit `k` set if chunk contains event kind `k`), `chunk_kind:u16`, `codec:u16`.

Enables `O(log C)` binary search for `seek_time` and `seek_pos`, and immediate chunk skipping by `kind_mask`.

### 5.3 Posting Lists (`KidxPosting`, 16 bytes)

Sorted lexicographically by `(key:u64, chunk_id:u32, flags:u32)`:
- **PC postings**: `key = pc >> 12` (4 KiB code page), `chunk_id`, `flags = 0`.
- **Address-write postings (KIDX v2)**: write-only, 64-byte cache-line granularity:
  - `key = (addr_space_id << 58) | ((addr >> 6) & 0x03ffffffffffffff)` (multi-line writes emit postings for each overlapped line).
  - `flags`: bit 0 = `KIDX_POST_WRITE`, bits `1..15` = `last_ev_idx` (highest write event index in chunk, capped at 32767), bits `16..23` = exact 8-byte-word write bitmap within the 64-byte cache line, bits `24..31` = 512-event skip-block-group bitmap (`1 << min(7, ev_idx >> 9)`).
  - KIDX v1 files (4 KiB page key `(addr_space_id << 52) | (addr >> 12)`) remain backward-readable.

Deduplicated per `(key, chunk_id)` during index build (sorted in place via a zero-stack `kidx_sift_down` heap sort in `tools/defogger/trace/index.asm`) so index size remains bounded while allowing `O(log P)` binary search and zero-false-positive 8-byte-slot chunk filtering for `last_write(address)`.

### 5.4 Multi-Resolution LOD Pyramid

- `KidxLodLevel` (24 bytes): `bucket_dt:u64` (power of 2, `L_k = L_0 << (2*k)`), `bucket_count:u32`, `reserved:u32`, `buckets_off:u64`.
- `KidxLodBucket` (64 bytes): `t_start:u64`, `total_count:u64`, `min_val:u64`, `max_val:u64`, `loss_count:u32`, `first_chunk_id:u32`, `kind_counts:u32[6]` (counts for kinds 1..6: `CPU_INSN`, `BRANCH`, `MEM_ACCESS`, `SYSCALL`, `SIGNAL`, `OTHER`).

`lod_query(t0, t1, width_px)`:
1. Computes `pixel_dt = max(1, (t1 - t0) / width_px)`.
2. Selects the finest level `L` with `bucket_dt >= pixel_dt` (or the coarsest level if `pixel_dt` exceeds all levels).
3. Binary-searches `t0` in level `L`'s sorted `KidxLodBucket` array (`O(log B)`).
4. Scans only buckets intersecting `[t0, t1)` (`O(width_px)`) and merges into `width_px` output pixel buckets.

Total complexity: **`O(log N + width_px)`**, independent of trace size.

### 5.5 Windowed KIDX Paging (`KidxPager`)

For huge traces where loading the entire `.kidx` into RAM is undesirable, `KidxPager` (`kidx_pager_open`, `kidx_pager_read`, `kidx_pager_seek_time`, `kidx_pager_seek_pos`, `kidx_pager_find_next`, `kidx_pager_last_write`) reads only the 96-byte `KidxHeader` on open and slides a caller-supplied bounded window buffer (`win_cap >= 4096`, e.g. 8–64 KiB) on demand, keeping index memory strictly `O(win_cap)` with exact parity against in-memory `KidxReader`.

---

## 6. Running Benchmarks

- Default test suite (~1e6 events, finishes in seconds):
  ```sh
  nice -n 10 bash tests/defogger/test_ktr.sh
  ```
- Opt-in 1e8-event benchmark:
  ```sh
  nice -n 10 KTR_BENCH=1 bash tests/defogger/test_ktr.sh
  ```
- Opt-in 1e9-event benchmark (requires ~25 GB free disk under `build/defogger/`):
  ```sh
  nice -n 10 KTR_BENCH=1 KTR_BENCH_EVENTS=1000000000 bash tests/defogger/test_ktr.sh
  ```
