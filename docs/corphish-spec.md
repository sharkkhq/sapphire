# Corphish (`CRPH`) v1.0 — Clean-Room Multi-Tier Compression Specification

**Corphish** (`std/compress/corphish.asm`, `std/compress/corphish/*.asm`) is Sapphire's freestanding, clean-room, multi-tier lossless compression family spanning the full **Ratio ↔ Decode Speed** Pareto frontier with a **single unified framing format and decompressor**.

All tiers use 100% original, openly specified wire formats built purely from published algorithms (LZ77/LZSS, repeat-offset caches, planar stream splitting, canonical Huffman, 4/8-way interleaved rANS, horizon-chunked forward arrival DP optimal parsing, reversible data transforms, and Lagrangian Rate-Distortion selection).

---

## 1. Tiers & Pre-Transforms

| Tier ID | Name | Role | Architecture | Target Profile |
| :---: | :--- | :--- | :--- | :--- |
| `0` | `RAW` | Uncompressed | Verbatim copy (incompressible fallback) | Memory-bandwidth speed |
| `1` | `RLE` | Constant quantum | 1-byte fill of entire quantum | Instantaneous |
| `2` | **`AquaJet`** | Ultra-fast LZ *(Selkie-class)* | Byte-aligned LZ, packed control byte, 3 repeat offsets, zero entropy coding, safe wildcopy + overlap broadcast | **3–5+ GB/s decode**, beats LZ4 in speed & ratio |
| `3` | **`WaterGun`** | Fast planar LZ *(Mermaid-class)* | Planar split streams (`tokens`, `literals`, `offsets_lo`, `offsets_hi`, `offsets_ext`, `lit_extra`, `ml_extra`), 3 rep-offsets, `RAW`/`RLE`/`HUFF4` | **1.5–2.5 GB/s decode**, ~Zstd-3 ratio |
| `4` | **`ViceGrip`** | Flagship balanced *(Kraken-class)* | Planar LZ + per-stream `RAW`/`RLE`/`HUFF4`/`RANS4`/`RANS8` + **sub-literals** (`lit - dst[pos - rep0]`) + 3 rep-offsets + greedy/lazy/**horizon forward-DP** parser (effort 1..9) | **1.0–1.8 GB/s decode**, rivals/beats Zstd-12..19 |
| `5` | **`CrabHammer`** | Max ratio *(Leviathan-class)* | Planar LZ + **multi-context literal streams** (2..8 static contexts: order-1 / stride-2 / stride-4 / stride-8) + sub-literals + **7 repeat offsets** + **2-pass iterative horizon forward-DP** parser | **500–900 MB/s decode**, rivals LZMA/Zstd-max |
| *(meta)* | **`Endeavor`** | Adaptive selector *(Hydra-class)* | Per-quantum Lagrangian R-D selector: `score = comp_bytes + (lambda * est_decode_ns) / 1024` across `Raw`/`RLE`/`AquaJet`/`WaterGun`/`ViceGrip`/`CrabHammer` + `Facade` | Optimal on heterogeneous archives & assets |

### `Facade` — Reversible Pre-Transforms (`facade_id` 0..10)

Applied to uncompressed quantum bytes *before* compression and inverted *after* decompression (100% bijective for every byte sequence and length, including non-multiples of stride). **Invariant:** whenever `facade_id != 0`, `RESET_HISTORY` MUST be active (quantum-local history only — LZ never reads across raw/transformed domain boundaries).

| ID | Name | Exact Bijection | Best For |
| :---: | :--- | :--- | :--- |
| `0` | `FACADE_NONE` | Identity | General text, already-compressed |
| `1` | `FACADE_DELTA1` | `std/enc/transforms.asm` `delta_encode(stride=1)` | Smooth gradients, 8-bit PCM |
| `2` | `FACADE_DELTA2` | `std/enc/transforms.asm` `delta_encode(stride=2)` | 16-bit PCM audio, 16-bit indices |
| `3` | `FACADE_DELTA4` | `std/enc/transforms.asm` `delta_encode(stride=4)` | 32-bit floats, RGBA8, `u32` tables |
| `4` | `FACADE_SHUFFLE2` | `std/enc/transforms.asm` `shuffle_encode(elem=2)` (tail verbatim) | 16-bit structured arrays |
| `5` | `FACADE_SHUFFLE4` | `std/enc/transforms.asm` `shuffle_encode(elem=4)` (tail verbatim) | Vertex buffers, `f32`/`u32`/RGBA8 |
| `6` | `FACADE_SHUFFLE8` | `std/enc/transforms.asm` `shuffle_encode(elem=8)` (tail verbatim) | `f64`/`u64` tables |
| `7` | `FACADE_BCJ_X86` | `transforms.bcj_x86_encode(..., start_ip=u32(q_idx << qlog))` | x86-64 ELF/PE/Mach-O binaries |
| `8` | `FACADE_BCJ_A64` | `transforms.bcj_a64_encode(..., start_pc=u32(q_idx << qlog))` | AArch64 ELF/Mach-O binaries |
| `9` | `FACADE_BCN_8B` | 8B block split: `n = len / 8`; `out[0..4n)` = low 4B of each block, `out[4n..8n)` = high 4B, tail `[8n..len)` verbatim | BC1 / BC4 GPU textures |
| `10` | `FACADE_BCN_16B` | 16B block split: `n = len / 16`; `out[0..8n)` = low 64-bit half-blocks, `out[8n..16n)` = high 64-bit half-blocks, tail `[16n..len)` verbatim | BC2 / BC3 / BC5 / BC7 GPU textures |

---

## 2. Binary Frame Format (`CRPH`)

All multi-byte integers are **little-endian**. Maximum cross-quantum lookback window is **`MAX_WINDOW = 8 MiB`** (`8388608` bytes).

### 2.1 Frame Header (16 bytes)
```text
Offset  Size  Field
0       4     magic             = 0x48505243 ("CRPH")
4       1     version           = 1 (reject != 1)
5       1     flags             bit 0: HAS_FRAME_CHECKSUM (low-32 of XXH3-64)
                                bit 1: HAS_SEEK_TABLE
                                bit 2: INDEPENDENT_QUANTA (reset history every quantum)
                                bit 3: HAS_QUANTUM_CRC32C
                                bits 4..7: reserved (must be 0; decoder rejects non-zero)
6       1     quantum_log       15..20 (quantum_size = 1 << quantum_log: 32 KiB .. 1 MiB; default 17 = 128 KiB)
7       1     reserved          = 0 (must be 0)
8       8     uncompressed_size u64 exact total uncompressed length (0 allowed)
```

Decoder validation on header parse:
- Reject `src_len < 16`, bad `magic`, `version != 1`, reserved bits non-zero, `quantum_log < 15 || quantum_log > 20`.
- Reject `uncompressed_size > dst_cap`.
- Reject `scratch_len < decompress_scratch_size(quantum_log)` (prevents attacker-controlled `quantum_log = 20` scratch overflow!).
- Compute `num_quanta = (uncompressed_size >> qlog) + ((uncompressed_size & (qsize - 1)) != 0)` (overflow-free!). If `HAS_SEEK_TABLE && num_quanta > 0xFFFFFFFF`, reject.

### 2.2 Quantum Sequence
For `uncompressed_size > 0`, there are `num_quanta` sequential quanta, each producing `q_raw_len = min(quantum_size, remaining)` bytes:

```text
Offset  Size  Field
0       1     mode_byte         high nibble = tier_id (0..5), low nibble = facade_id (0..10; reject > 10 or tier > 5)
1       1     qflags            bit 0: SUB_LITERAL (ViceGrip/CrabHammer: lit = (b - dst[pos - rep0]) & 0xFF)
                                bits 1..3: LIT_CTX_MODE (CrabHammer only; must be 0 for other tiers:
                                  0=1 ctx, 1=pos&1 (2), 2=pos&3 (4), 3=pos&7 (8), 4=prev>>6 (4), 5=prev>>5 (8); reject 6..7)
                                bit 4: RESET_HISTORY (reset repeat offsets & window to quantum start)
                                bits 5..7: reserved (must be 0)
2       4     comp_len          u32 exact payload byte count following header (and optional CRC32C)
[6]     [4]   quantum_crc32c    present iff frame.flags & HAS_QUANTUM_CRC32C:
                                CRC32C(qheader[0..6] || payload[0..comp_len])
...     comp_len bytes          tier payload
```

Strict quantum invariants:
- **`facade_id != 0`**: MUST have `(frame.flags & INDEPENDENT_QUANTA) || (qflags & RESET_HISTORY)` — decoder rejects otherwise. History is strictly quantum-local (`1 <= off <= q_pos`).
- **`RAW` (`tier_id == 0`)**: `facade_id == 0`, `(qflags & ~RESET_HISTORY) == 0`, `comp_len == q_raw_len`.
- **`RLE` (`tier_id == 1`)**: `facade_id == 0`, `(qflags & ~RESET_HISTORY) == 0`, `comp_len == 1` (single fill byte).
- **Tier `2..5`**: `comp_len <= quantum_size + 64` (encoder always falls back to `RAW` whenever compressed payload `>= q_raw_len`).

### 2.3 Optional Frame Footer
- If `frame.flags & HAS_FRAME_CHECKSUM`: `u32` equal to `u32(xxh3_64(uncompressed_data))`.
- If `frame.flags & HAS_SEEK_TABLE`:
  - `u32[num_quanta]` — total on-wire byte size of each quantum (`6 + (has_qcrc ? 4 : 0) + comp_len`)
  - `u32` `num_quanta`
  - `u32` `0x4B454553` (`"SEEK"`)
- Full-frame `decompress` requires exact consumption of all footer bytes (`src_pos == src_len`).

---

## 3. Shared Sub-Stream Entropy Envelope (`entropy.asm`)

Used by `WaterGun`, `ViceGrip`, and `CrabHammer` for each planar sub-stream. ULEB128 headers are capped to **max 4 bytes** (rejecting non-minimal encodings and values `> max_allowed_len`):

```text
byte 0:        ent_mode
                 0 = ENT_RAW   : ULEB128(raw_len) followed directly by raw_len verbatim bytes (NO payload_len; zero-copy alias into src!)
                 1 = ENT_RLE   : ULEB128(raw_len) [must be >= 1] followed by 1 fill byte (NO payload_len!)
                 2 = ENT_HUFF4 : ULEB128(raw_len) [must be >= 4] + ULEB128(payload_len) + [table_hdr || 4 bitstreams]
                 3 = ENT_RANS4 : ULEB128(raw_len) [must be >= 4] + ULEB128(payload_len) + [freq_hdr || rans_4way]
                 4 = ENT_RANS8 : ULEB128(raw_len) [must be >= 8] + ULEB128(payload_len) + [freq_hdr || rans_8way]
```

- **Empty stream (`raw_len == 0`)**: MUST use `ENT_RAW` (encoded as just 2 bytes `0x00, 0x00`).
- **Semantic ceilings checked BEFORE decoding:**
  - `tokens.raw_len <= (q_raw_len / 3) + 1` (since every non-final LZ token produces a match of `>= 3` bytes!)
  - `sum(literals[c].raw_len) <= q_raw_len`
  - `offsets_lo.raw_len == offsets_hi.raw_len <= tokens.raw_len`
- **`ENT_HUFF4` (4-way round-robin Canonical Huffman, max 11 bits):**
  - `byte 0`: `num_syms_m1` (`1..255` -> `2..256` symbols; at least 2 symbols must have `len > 0`; forbid 1-symbol Huffman).
  - `ceil(num_syms / 2)` packed 4-bit code lengths (lo nibble then hi nibble; every nibble `<= 11`).
  - **Strict Kraft equality:** $\sum_{L_s > 0} 2^{11 - L_s} == 2048$ (guarantees all 2048 O(1) LUT slots are valid!).
  - `ULEB128[3]` (`len0, len1, len2`); `len3 = remaining_payload - (len0 + len1 + len2)` (reject underflow).
  - Round-robin lane assignment: `dst[i]` comes from lane `i & 3` (LSB-first bitstreams, 0-padded final byte).
- **`ENT_RANS4` / `ENT_RANS8` (via `std/enc/rans.asm`, 12-bit scale `M = 4096`):**
  - Frequency header commands until 256 symbols decoded:
    - `0x00..0x7F`: run of `(b + 1)` zero-frequency symbols
    - `0x80..0xBF`: 1 symbol with `freq = (b - 0x80) + 1` (`1..64`)
    - `0xC0..0xCF`: 1 symbol with `freq = (((b & 0x0F) << 8) | next_byte) + 1` (`1..4096`)
    - `0xD0..0xDF`: run of `(b & 0x0F) + 2` consecutive `freq = 1` symbols (compact rare-symbol tails!)
    - `0xE0..0xFF`: reserved (decoder MUST reject!)
  - Reject if symbol count != 256 or `sum(freqs) != 4096`.
  - Pass `coded_slice = payload[table_hdr_len .. payload_len]` directly to `rans.decode_4way` / `rans.decode_8way`!

---

## 4. Tier Payload Specifications

### 4.1 `AquaJet` (Tier 2 — Ultra-Fast Byte-Aligned LZ)
- Initial repeat offsets: `rep0 = 1, rep1 = 4, rep2 = 8`.
- **Token (`u8`):** `lit_code = tok >> 5` (`0..7`), `off_code = (tok >> 3) & 3` (`0=rep0, 1=rep1, 2=rep2, 3=explicit`), `ml_code = tok & 7` (`0=literal-only final token, 1..6 => ml = ml_code + 2 [3..8], 7 => ml = 9 + extra`).
- Length extension: add bytes while `b == 255`, accumulated in `u64` with immediate `<= dst_rem` check.
- Explicit offset (`off_code == 3`): read `u16_le`; if `0`, read `u32_le` (reject `< 65536` non-canonical!). Rotate `new -> rep0 -> rep1 -> rep2`.
- **`ml_code == 0` rule:** Valid ONLY as the final token (`off_code` MUST be `0`, no offset/extra read, no rep rotation, and MUST satisfy `dst_pos == q_raw_len && src_pos == comp_len` immediately after literal copy!).
- **Safe wildcopy:** Fast 8/16-byte copy while `dst_rem >= 32 && src_rem >= 32` (`offset >= 16`); 8-byte broadcast for `offset in {1, 2, 4}`; exact byte loop near `dst_end` (zero caller over-allocation required!).

### 4.2 Unified Planar Layout (`WaterGun`, `ViceGrip`, `CrabHammer`)
All three planar tiers share the exact same **split-offset** and **fast extra-length** conventions:
- **Split Offsets (`offsets_lo`, `offsets_hi`, raw `offsets_ext`):**
  - `lo = offsets_lo[i]`, `h = offsets_hi[i]`:
    - `h < 0xF0`: `off = (h << 8) | lo` (`1 .. 61,439`; `off == 0` unconditionally illegal!)
    - `0xF0 <= h <= 0xFE`: read 1 byte `b` from `offsets_ext`: `off = ((((h - 0xF0) << 8) + b + 0xF0) << 8) | lo` (`61,440 .. 1,044,479`)
    - `h == 0xFF`: read `u16_le w` from `offsets_ext`: `off = ((w + 0xFF0) << 8) | lo` (`1,044,480 .. 16,777,215`; capped by `MAX_WINDOW = 8 MiB`)
  - `offsets_ext` is prefixed by `ULEB128(ext_len)` + raw bytes (zero entropy overhead, zero bit-reader!).
- **Fast Extra Lengths (`lit_extra`, `ml_extra`):**
  - Each extra value is encoded as: `b < 254` => `b`; `b == 254` => `254 + u16_le`; `b == 255` => `u32_le` (1 branch, zero varint loop, canonical bounds!).
- **Sub-Literal Overlap Rule (`qflags & SUB_LITERAL`):**
  - For each literal run of length `L`, split `prefix = min(L, rep0 - hist_pos)` (when `hist_pos < rep0`) copied verbatim (`ref = 0`).
  - For remaining literals: `dst[pos] = (sub_lit + dst[pos - rep0]) & 0xFF`. **16-byte SIMD add is ONLY valid when `rep0 >= 16`**; when `rep0 < 16`, decode sequentially (`u8`, or `u32`/`u64` for `rep0 >= 4`/`8`).

#### `WaterGun` (Tier 3)
- Sub-streams (modes limited to `RAW`/`RLE`/`HUFF4`): `tokens`, `literals`, `offsets_lo`, `offsets_hi`, `offsets_ext` (raw), `lit_extra`, `ml_extra`.
- Same 3-rep LRU (`1, 4, 8`) and token format as `AquaJet`.

#### `ViceGrip` (Tier 4)
- Same 7 sub-streams as `WaterGun`, with full entropy modes (`RAW`/`RLE`/`HUFF4`/`RANS4`/`RANS8`) + optional `SUB_LITERAL`.
- **Effort levels `1..9`**:
  - `1..3`: Fast hash table / 1-step lazy matching.
  - `4..6`: Hash-chain match finder (depth 16..64) + lazy matching + automatic `SUB_LITERAL` trial.
  - `7..9`: Hash-chain match finder + **Horizon-Chunked Forward Arrival DP (`OPT_HORIZON = 4096`)** tracking exact `rep[0..2]` and `SUB_LITERAL` prices in constant L2-resident scratch (`128 KiB`), seeded by a fast lazy pre-pass!

#### `CrabHammer` (Tier 5)
- Initial repeat offsets: **`rep[0..6] = {1, 4, 8, 12, 16, 24, 32}`** (LRU promotion).
- Token (`u8`): `lit_code = tok >> 6` (`0..2`, `3 => 3 + lit_extra`), `ml_code = (tok >> 3) & 7` (`0=final literal-only`, `1..6 => 3..8`, `7 => 9 + ml_extra`), `off_code = tok & 7` (`0..6 => rep[0..6]`, `7 => explicit`).
- **Multi-Context Literal Streams (`num_ctx in {1, 2, 4, 8}` per `qflags.LIT_CTX_MODE`):**
  - `0`: 1 stream; `1`: `pos & 1` (2); `2`: `pos & 3` (4); `3`: `pos & 7` (8); `4`: `prev_byte >> 6` (4); `5`: `prev_byte >> 5` (8).
  - **Exact `prev_byte` definition:** `prev_byte = (hist_pos > 0) ? dst[pos - 1] : 0`, evaluated **after** reconstructing `dst[pos - 1]` (even when `SUB_LITERAL == 1`).
  - Decoder checks `lit_cur[ctx] < lit_end[ctx]` on every literal and requires `lit_cur[c] == lit_end[c]` for all `c` at quantum end!
- **2-Pass Iterative Horizon Forward-DP**: Pass 1 seeded from fast lazy pre-pass → empirical Q10.6 bit-costs (clamped zero-count floor `norm_freq = 1`) → Pass 2 re-parse → emit!

#### `Endeavor` (Adaptive Meta-Encoder)
- Fast pre-check (constant -> `RLE`; high-entropy -> `RAW`), optional `Facade` trial (`NONE`, `DELTA*`, `SHUFFLE*`, `BCJ_*`, `BCN_*`), evaluates candidate tiers by:
  $$\text{Score} = \text{comp\_bytes} + \frac{\lambda \cdot \text{est\_decode\_ns}}{1024}$$
  selecting the Pareto-optimal `(tier, facade, qflags)` per quantum!

---

## 5. Scratch Sizing, Safety & SIMD Architecture
- **Caller-owned scratch:** `decompress_scratch_size(quantum_log)` = `2 * (1 << quantum_log) + 32768` (~288 KiB at default `quantum_log = 17`), reusing sub-stream scratch for out-of-place `Facade` decode after LZ finishes!
- **Zero heap, zero globals, 0-byte import, pin-safe, 6-ABI (`<= 4` register args).**
- **Two-layer implementation:**
  1. `region text`: 100% 6-ABI portable GP scalar (`--no-simd --std-pin --pin-safe --lint --fmt` proven on `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
  2. Opt-in `region text_avx2, requires=avx2` (x86-64) & `region text_asimd, requires=asimd` (AArch64) for `facade` (byte-shuffle/delta/BCn), `entropy` (4/8-way decode), and wildcopy!
