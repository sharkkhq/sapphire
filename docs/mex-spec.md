# MEX v1 (`MEX1` / `MATS`) Normative Specification

## 1. Scope & Design Principles

**MEX v1** (`.mex` authoritative UTF-8 text and `.mexb` deterministic binary container) is a universal 3D asset and GPU material exchange format designed for zero-copy runtime loading, strict validation, and direct bindless GPU consumption.

- **Single Canonical Coordinate System**: Y-up, right-handed (`+X` right, `+Y` up, `+Z` toward viewer), `1.0 unit = 1.0 meter`, Counter-Clockwise (CCW) front-face winding, `(0, 0)` top-left texture UVs, `+Y` tangent-space normal maps with explicit `bitangent_sign` in `qtangent32` bit 31. Headers carry zero axis/handedness/winding flags.
- **Explicit Refusals**: No embedded scripts or IK VMs, no raw shader source strings, no scene graphs/cameras/lights, no external URIs or path traversals (`..`, leading `/`, `\`, `:`), no serial arithmetic/range coders, and no `>= 4,096`-vertex inline ASCII dumps in `.mex`.
- **Companion Formats**:
  - Textures are content-addressed **`TEX1`** (`.tex`, `std/image/tex.asm`) assets referenced by `BLAKE3-256` hash.
  - Archive streaming pairs `mex_filter`-pre-filtered `.mexb` payloads with **`SPK1`** (`std/storage/spk.asm`) `64 KiB` LZ4/ZSTD chunks.

---

## 2. Container Envelope (`.mexb`)

All binary fields are **little-endian**, naturally aligned `layout=c`, with **zero implicit padding**. Every GPU-read struct (`MexVertexChunk`, `MexMeshletDesc`, `MexMeshletCone`, `MexDynamicBound`, `MexVpos`, `MexVattr`, `MexSkin2Bone`, `MexSkin4Compact`, `MexSkin4Wide`, `MexMorphDelta`, `MexBonePoseDelta`, `MexMaterialParams`) contains strictly 32-bit/64-bit/128-bit words (`u32`, `i32`, `f32`, `[N]f32`, `[N]u32`) — zero `u8`/`u16` fields. CPU-side metadata and packed track structs (`MexHeader`, `MexRetargetEntry`, `MexTrackDesc`, `MexQuatKey48`, `MexEventHook`, `MexVisemeKey`, `MexMatSectionHeader`, `MexMaterialSlotDesc`, `MexTextureRef`, `MexTintBinding`, `MexLossDisclosure`) may use fixed-width `u8`/`u16` fields with explicit zero-padding invariants.

```text
Offset 0x0000 (Page 0 — Isolated Header & Section Directory):
  MexHeader (128 B, magic="MEX1", header_crc32c, payload_blake3)
  MexSectionDesc[section_count] (32 B x 0..16, sorted strictly ascending by kind)
  Zero-filled padding to payload_off:
    page_shift = 14 (16 KiB standalone default)
    page_shift = 12 ( 4 KiB minimum standalone mmap)
    page_shift =  0 (inline SPK1: align16(128 + 32 * section_count))
Offset payload_off:
  16-byte aligned, disjoint, monotonically ordered section payloads
EOF == file_bytes
```

### 2.1 Asset Kinds (`MexHeader.kind`)

| Constant | Value | Primary Sections |
| :--- | ---: | :--- |
| `MEX_KIND_ASSET` | `0` | Any coherent bundle (`VCHUNKS..REGI`) |
| `MEX_KIND_MESH` | `1` | `VCHUNKS`, `VPOS`, `VATTR`, `MVERTS`, `MTRIS`, `MDESC`, `LODS` (+ optional `VSKIN`, `VMORPH`, `MCONES`, `COLLIDER`, `MREF`) |
| `MEX_KIND_RIG` | `2` | `SKEL` (+ optional retargeting, sockets, bone-pose morphs) |
| `MEX_KIND_CLIP` | `3` | `CLIPS` (+ optional events, visemes, `MREF` to target rig) |
| `MEX_KIND_MAT` | `4` | `MATS` (+ optional `MREF` to `TEX1` hashes) |

### 2.2 Header Flags (`MexHeader.flags`)

Unknown flag bits (`& ~0x1F != 0`) MUST be rejected with `MEX_ERR_INVAL`:
- `MEX_HDR_F_STATIC_MESH` (`1 << 0`): Rigid asset; `MEX_SEC_MCONES` allowed.
- `MEX_HDR_F_SKINNED` (`1 << 1`): Skinned asset; `MEX_SEC_MCONES` and `MEX_MLT_F_STATIC_CONE_VALID` MUST be absent.
- `MEX_HDR_F_MORPHED` (`1 << 2`): Morphed asset; `MEX_SEC_MCONES` and `MEX_MLT_F_STATIC_CONE_VALID` MUST be absent.
- `MEX_HDR_F_HAS_REGI_SRC` (`1 << 3`): Optional unmapped parametric source capsule attached (`MEX_SEC_REGI`).
- `MEX_HDR_F_FILTERED_SPK` (`1 << 4`): Sections pre-filtered with `mex_filter`.

### 2.3 Canonical Section Kinds (`MexSectionDesc.kind`)

Section directory entries MUST be unique and sorted strictly ascending:

| Kind | ID | Description |
| :--- | :---: | :--- |
| `MEX_SEC_VCHUNKS` | `0x0001` | `MexVertexChunk` (`32 B`) spatial lattice origins |
| `MEX_SEC_VPOS` | `0x0002` | `MexVpos` (`8 B/vert`) integer-lattice local coords + AO8 + vflags |
| `MEX_SEC_VATTR` | `0x0003` | `MexVattr` (`8 B/vert`) `qtangent32` + `uv0_f16x2` |
| `MEX_SEC_VEXTRA` | `0x0004` | Optional sway + four extra UV pairs (see §3.5) |
| `MEX_SEC_VSKIN` | `0x0005` | `MexSkin2Bone` (`8 B`), `MexSkin4Compact` (`8 B`), or `MexSkin4Wide` (`16 B`) |
| `MEX_SEC_VMORPH` | `0x0006` | `MexMorphDelta` (`12 B/delta`) sparse vertex morph deltas |
| `MEX_SEC_MVERTS` | `0x0007` | Meshlet vertex references (packed `u16x2` interior or `u32` cross-chunk) |
| `MEX_SEC_MTRIS` | `0x0008` | Meshlet `u8` micro-indices (`0..63`, 4-byte padded per meshlet) |
| `MEX_SEC_MDESC` | `0x0009` | `MexMeshletDesc` (`32 B`) bind-pose bounds & offsets |
| `MEX_SEC_MCONES` | `0x000A` | `MexMeshletCone` (`4 B`, static meshes only) |
| `MEX_SEC_LODS` | `0x000B` | LOD switch thresholds & submesh ranges |
| `MEX_SEC_MATS` | `0x000C` | `MATS` unified GPU material section (`MexMatSectionHeader` + 5 tables) |
| `MEX_SEC_SKEL` | `0x000D` | `MexBone` (`64 B`) topological hierarchy (`-1 <= parent_idx < self_idx`), plus optional `MEX_SEC_F_SKEL_HAS_IBMS_NAMES` (`1 << 5`) IBMs & UTF-8 bone name pool |
| `MEX_SEC_CLIPS` | `0x000E` | `MexClipHeader` (`48 B`), `MexTrackDesc` (`32 B`), `MexQuatKey48` (`8 B`), `MexEventHook` (`24 B`), `MexVisemeKey` (`16 B`) |
| `MEX_SEC_COLLIDER` | `0x000F` | `MexSdfColliderDesc` (`48 B`) narrow-band `snorm16` `8^3` BrickTree SDF |
| `MEX_SEC_MREF` | `0x0010` | `MexExternalRef` (`48 B`) content-addressed `BLAKE3-256` references + confined hints |
| `MEX_SEC_TEXTURES` | `0x0011` | Optional embedded `TEX1` texture table |
| `MEX_SEC_REGI` | `0x0012` | Optional unmapped parametric authoring source capsule |

---

## 3. Core Algorithms & Invariants

### 3.1 0-ULP Integer-Lattice Position Reconstruction

For a vertex in chunk `c` with `base_i32` and local `u16` offsets:
```text
g = base_i32 + i32(local_u16)          // invariant: |g_k| <= 2^24 (16,777,216)
scale_f32 = bitcast_f32((127 + grid_exp) << 23)   // grid_exp in [-63, +40]
p_model = f32(g) * scale_f32           // 0-ULP exact exponent shift, zero FP addition
```
Two vertices on opposite sides of a `MexVertexChunk` boundary representing the same physical point share the identical integer `g` and reconstruct the bit-for-bit identical `f32x3` position across all CPU and GPU targets.

### 3.2 `qtangent32` Packing

- Bit `31`: `bitangent_sign` (`0` → `+1.0`, `1` → `-1.0`)
- Bits `[30:29]`: `max_comp_idx` (`0..3`, omitted largest-magnitude quaternion component `>= 0`)
- Bits `[28:19]`: `c0` (10-bit unsigned mapped from `[-1/sqrt(2), +1/sqrt(2)]`)
- Bits `[18:9]`: `c1` (10-bit unsigned mapped from `[-1/sqrt(2), +1/sqrt(2)]`)
- Bits `[8:0]`: `c2` (9-bit unsigned mapped from `[-1/sqrt(2), +1/sqrt(2)]`)

### 3.3 Hamilton Largest-Remainder Skin Quantization & `O(V)` Seam-Twin Proof

- Float weights are quantized to exact integer sum `S` (`255` for `MexSkin4Compact`, `65535` for `MexSkin2Bone` and `MexSkin4Wide`) using Hamilton's largest-remainder method with tie-breaking by `(remainder DESC, joint_idx ASC)`.
- Zero-weight slots are canonicalized to `(joint_idx = 0, weight = 0)` and influences are sorted by `(weight DESC, joint_idx ASC)`.
- `mex_validate_mexb` enforces that `MexVertexChunk` intervals contiguously and disjointly partition `[0..vertex_count)` and hashes each vertex's global integer lattice coordinate `(gx, gy, gz)` into a caller-provided open-addressed table in a single `O(V)` pass.
- When `MEX_SEC_VMORPH` is present, `vertex_count` MUST be `<= 65,536` (matching the `u16` vertex index in `MexMorphDelta.vertex_and_target`), and entries MUST be sorted strictly ascending by `(vertex_idx << 16) | target_idx` with `vertex_idx < vertex_count`. Seam-twin morph delta comparison uses binary search (`O(V log M + M)` total).
- Any non-`MEX_VFLAG_SPLIT_INTENTIONAL` seam-twin collision with differing skinning words or morph position deltas fails with `MEX_ERR_INVAL`.

### 3.4 Extended `SKEL` Inverse Bind Matrices & UTF-8 Bone Name Pool

- `MEX_SEC_F_SKEL_HAS_IBMS_NAMES` (`1 << 5`) is permitted **only** on `MEX_SEC_SKEL` (rejected on any other section kind with `MEX_ERR_INVAL`).
- When `MEX_SEC_F_SKEL_HAS_IBMS_NAMES` is clear, `MEX_SEC_SKEL` has exact length `bone_count * 64` (`MexBone[bone_count]`, `elem_stride == 64`).
- When `MEX_SEC_F_SKEL_HAS_IBMS_NAMES` is set (`elem_count == bone_count`, `elem_stride == 64`), the section payload is laid out contiguously as:
  1. `[0 .. bone_count * 64)`: `MexBone[bone_count]`
  2. `[bone_count * 64 .. bone_count * 128)`: `f32[bone_count * 16]` column-major `4×4` `inverseBindMatrices` (`64 B` per bone; every float MUST be finite — `NaN`/`±Inf` fails with `MEX_ERR_INVAL`)
  3. `[bone_count * 128 .. byte_len)`: exactly `bone_count` contiguous NUL-terminated strict RFC 3629 UTF-8 bone names (`[name_0, 0x00, name_1, 0x00, ...]`) with zero trailing unconsumed bytes after the `bone_count`-th NUL.
- Every bone `i` MUST satisfy `MexBone[i].name_hash == mex_bone_name_hash(name_i_ptr, name_i_len)`, where `mex_bone_name_hash` is 32-bit FNV-1a (`offset_basis = 0x811C9DC5`, `prime = 0x01000193`, yielding `0x811C9DC5` for an empty name).

---

### 3.5 `VEXTRA` Sway and UV4 Streams

`MEX_SEC_VEXTRA` is optional. When present it MUST correspond to `MEX_SEC_VPOS`: `elem_count` is exactly the VPOS element count and `MexHeader.vertex_count`, in the same vertex order. The full validator also requires `VCHUNKS` and `VPOS` when VEXTRA is present. Every section payload is little-endian; the layout below is relative to `MexSectionDesc.byte_off` and repeats `elem_count` times with no padding or trailing bytes for flagged streams.

| Section flag | Byte offset in each vertex | Wire data |
| :--- | :--- | :--- |
| `MEX_SEC_F_VEXTRA_SWAY` (`1 << 6`) | `0` when present | Two `f32` values (8 B), in order; no wind semantic interpretation |
| `MEX_SEC_F_VEXTRA_UV4_F32` (`1 << 7`) | `0` without sway, `8` with sway | Four `f32` `(u, v)` pairs, `uv1` through `uv4` (32 B) |
| `MEX_SEC_F_VEXTRA_UV4_F16` (`1 << 8`) | `0` without sway, `8` with sway | Four IEEE-754 binary16 `(u, v)` pairs, `uv1` through `uv4` (16 B) |

The two UV4 flags are mutually exclusive. The exact flagged `elem_stride` is `8` (sway only), `16` (F16 UV4 only), `24` (sway + F16 UV4), `32` (F32 UV4 only), or `40` (sway + F32 UV4). Flagged `byte_len == elem_count * elem_stride` exactly, including zero vertices; a flagged zero-count stream still declares its stride. For a section with **no** sway/UV4 flags, legacy data is opaque: do not infer sway, UVs, wind, or vertex color from its byte pattern or stride. A nonzero legacy stride must satisfy `byte_len == elem_count * elem_stride`; zero stride is permitted for legacy data (including opaque bytes), as in the original validator. The checked view reports that section as unsupported; it does not expose a channel pointer or decode it. Section absence is distinct from an unsupported present section and from malformed flagged streams. Generic flags such as `MEX_SEC_F_GPU_UPLOAD` do not identify a channel.

Hydro API (`std/scene/mex.hydro`, `decode` region):

- `mex_vextra_view(buf, len, out: *VextraView): i32` snapshots the header/directory and checks VPOS/header count parity, bounds, flags, and stride; it does **not** authenticate the file (call `mex_validate_mexb` for CRC32C/BLAKE3 and full validation). It returns `MEX_OK` for known flagged streams, `MEX_ERR_ABSENT` for a missing section, `MEX_ERR_UNSUPPORTED` for valid unflagged legacy data, and `MEX_ERR_INVAL` for malformed input. The view is cleared on failure; unsupported views retain only count/stride and the unsupported encoding; absent/malformed views have distinct `uv4_encoding` values.
- `VextraView` contains `data: *const u8` (borrowed section base; null on absent/unsupported/malformed), `byte_len: u64`, `vertex_count: u32`, `stride: u32`, `sway_offset: u32`, `uv4_offset: u32`, and `uv4_encoding: u32`. `MEX_VEXTRA_OFFSET_NONE` (`0xFFFFFFFF`) marks absent channels. Encodings are `MEX_VEXTRA_UV4_NONE` (sway-only or section absent), `MEX_VEXTRA_UV4_F32`, `MEX_VEXTRA_UV4_F16`, `MEX_VEXTRA_UV4_UNSUPPORTED`, and `MEX_VEXTRA_UV4_MALFORMED`. The final `reserved` field is zero. The file must remain alive and unchanged while borrowing; the view may be passed to `mex_vextra_unpack*` without revalidating the file.
- `mex_vextra_borrow_uv4(view): *const f32` returns the source pointer without copying **only** for UV-only F32 (`stride == 32`, offset `0`, no sway); it returns null for every other layout (including interleaved F32) and for invalid/unsupported/absent views. The returned pointer has no extra alignment guarantee beyond the file's alignment; treat it as a byte-backed borrowed view on unaligned input. It points to eight `f32` values per vertex, ordered `u1,v1,u2,v2,u3,v3,u4,v4`; a zero-count valid view may return a one-past pointer.
- `mex_vextra_unpack_uv4(view, out, capacity): i32` and `mex_vextra_unpack_sway(view, out, capacity): i32` unpack to tightly packed caller-owned `f32` storage. UV4 writes eight floats per vertex (`u1,v1,...,u4,v4`); sway writes two floats per vertex. F16 converts IEEE-754 binary16 to binary32; F32 and sway preserve the source bits, including nonfinite representations. `capacity` is a count of **f32 elements**, not bytes; insufficient capacity returns `MEX_ERR_NOSPACE` before any write. A missing channel returns `MEX_ERR_ABSENT`; unsupported/malformed views retain their respective statuses.
- `mex_vextra_unpack(view, sway_out, sway_capacity, uv4_out, uv4_capacity): i32` optionally unpacks both channels and preflights both before either write. Pass null and capacity zero to skip a channel; a requested absent channel returns `MEX_ERR_ABSENT`. All unpackers preserve vertex order and never reorder or reinterpret a channel.

---

## 4. Unified GPU Material Contract (`MATS`)

`MEX_SEC_MATS` (magic `"MATS"` / `0x5354414D`, version `1`) begins with a `64 B` `MexMatSectionHeader` anchoring five aligned tables:
1. `MexMaterialSlotDesc[]` (`32 B`, 8-byte aligned)
2. `MexMaterialParams[]` (`128 B`, **16-byte aligned**, zero `u8`/`u16` fields)
3. `MexTextureRef[]` (`48 B`, 8-byte aligned, referencing `TEX1` `BLAKE3-256` hashes)
4. `MexTintBinding[]` (`32 B`, 8-byte aligned)
5. `MexLossDisclosure[]` (`32 B`, 8-byte aligned)

`mex_validate_mats` enforces:
- Strictly monotonic, non-overlapping table intervals: `64 <= slots_off`, `slots_off + slots_bytes <= params_off`, `params_off + params_bytes <= tex_refs_off`, `tex_refs_off + tex_refs_bytes <= tints_off`, `tints_off + tints_bytes <= losses_off`, `losses_off + losses_bytes <= len`.
- `MEX_MATS_F_HAS_LOSS_TABLE` parity with `loss_disclosure_count > 0`.
- All floats in `MexMaterialParams` and `MexTintBinding` are finite (rejects `NaN`/`±Inf`).
- `roughness_factor` and `clearcoat_roughness` in `[0.04, 1.0]`.
- `metallic_factor`, `ao_strength`, `alpha_cutoff`, `clearcoat_factor`, `transmission_or_fresnel` in `[0.0, 1.0]`.
- `ior >= 1.0`, `diffuse_scale_linear >= 0.0`, `shading_model <= 5`.
- Every `tex_bindless_idx[i]` is either `0xFFFFFFFF` (`MEX_BINDLESS_UNBOUND`) or satisfies `(idx >> 24) <= 254` and `(idx & 0x00FFFFFF) <= 0x00FFFFFE`.
- No duplicate `MexTextureRef.slot_index` within any material's texture reference range; valid `blend_src_factor`/`blend_dst_factor` (`<= 18`), `tint_channel_mask <= 0x0F`, NUL-terminated `name_str_off` (when non-zero), and in-bounds `detail_str_off + detail_str_len <= len`.
- Zero unknown flag bits in every header and descriptor.

### 4.1 Generalized Multi-Layer Material Blending (`MEX_MAT_F_LAYER_BLEND`)

When `MEX_MAT_F_LAYER_BLEND` (`1 << 12`) is set in `MexMaterialParams.material_flags`, the bindless texture slots carry a generalized multi-layer blend contract (while `MexMaterialParams` remains exact `128 B`):
- `MEX_TEX_SLOT_ALBEDO (0)`: Layer 0 Albedo (sRGB, e.g. `BC7`).
- `MEX_TEX_SLOT_AUX_TSEQ (7)`: Layer 1 Albedo (sRGB, e.g. `BC7`).
- `MEX_TEX_SLOT_TINT_MASK (4)`: Linear Blend Mask (`R` channel in `[0, 1]`, linear color space, e.g. `BC4` or `RGBA8`).
- `MEX_TEX_SLOT_DETAIL_COAT (5)`: Optional Macro Detail Overlay (evaluated as `MODULATE2X` when `MEX_MAT_F_MODULATE2X` is also set).
- `MEX_TEX_SLOT_NORMAL (1)` / `MEX_TEX_SLOT_MRAO (2)`: Optional Layer 0 / Layer 1 tangent-space normals (linear, e.g. `BC5`).

---

## 5. Reversible Pre-Filter (`mex_filter`)

`mex_filter_encode` / `mex_filter_decode` provide bit-exact reversible pre-filtering for `SPK1` chunk compression:
- `MEX_SEC_VPOS`: 4-lane `u16` wrapping delta + 8-plane byte transpose.
- `MEX_SEC_VATTR`: 8-plane byte transpose.
- `MEX_SEC_MVERTS`: sequential `u16` wrapping delta + 2-plane byte transpose.
- `MEX_SEC_MTRIS`: sequential `u8` wrapping delta.

---

## 6. Authoritative `.mex` Text Grammar (Tier 1 & Tier 2)

- **Encoding**: UTF-8 without BOM (BOM → `MEX_ERR_SYNTAX`). `LF` and `CRLF` accepted; bare `CR` rejected (`MEX_ERR_SYNTAX`).
- **Header**: Mandatory `mex 1`, `units m|cm|mm`, `coords y-up right-handed`.
- **Acyclic References**: `@name` MUST reference a lexically earlier top-level declaration (`ref`, `material`, `mesh`, etc.); forward/undefined/cyclic references fail with `MEX_ERR_INVAL`.
- **Two-Tier Geometry Rule**: Inline `v`/`tri` statements are permitted only for `< 4,096` total vertices (`>= 4,096` → `MEX_ERR_LIMIT`). Heavy streams MUST live in `.mexb` payloads referenced via `ref <name> blake3:<64-hex> [hint "<confined-rel-path>"]`.
- **Canonical Floats**: `NaN`/`±Inf` rejected (`MEX_ERR_RANGE`); writer canonicalizes `-0.0` to `0`.

---

## 7. Security & TOCTOU Validation Contract

1. **Snapshot-Before-Validate**: `mex_validate_mexb` and `mex_validate_mats` copy headers and section directories into private memory before inspecting any field (safe against both TOCTOU races and unaligned input buffers).
2. **Full-File Cryptographic Integrity**: `header_crc32c` (Castagnoli CRC32C over `[0x00..0x80)` with field zeroed) and `payload_blake3` (`BLAKE3-256` over **`[0x80..file_bytes)`**, covering `MexSectionDesc[]`, Page-0 padding, and all section payloads, compared in constant time via `ct_eq`) authenticate 100% of the container with zero unauthenticated bytes. All Page-0 and inter-section alignment padding bytes MUST be `0x00`.
3. **Strict Bounds & Fixed Strides**: Every fixed-stride section kind enforces its exact normative `elem_stride` (`!= 0`), `MexHeader` counts match actual section element counts, vertex attribute/skin/morph sections require `VCHUNKS`, all arithmetic is overflow-checked against `file_bytes`, and `MREF` hints refuse `..`, leading `/`, `\`, `:`, and control characters.

---

## 8. Pay-for-What-You-Use Library Regions (`decode` / `encode` / `text`)

`std/scene/mex.asm` (compiled from `std/scene/mex.hydro`) and `std/scene/mex_filter.asm` (compiled from `std/scene/mex_filter.hydro`) expose three regions so callers only link the surface they use; importing a module emits 0 bytes until a region is emitted:

- **`mex.decode`**: shared math, UTF-8, CRC32C, alignment, and section-stride validation helpers plus all read/validate exports (`mex_lattice_decode_pos`, `mex_unpack_qtangent32`, `mex_skel_read_ibm`, `mex_skel_read_name`, `mex_find_section`, `mex_vextra_view`, `mex_vextra_borrow_uv4`, `mex_vextra_unpack{,_uv4,_sway}`, `mex_validate_mexb`). Standalone `emit mex.decode` has **zero references** to any encoder/builder function.
- **`mex.encode`**: all encode/quantize/build exports and encoder-only helpers (`mex_lattice_encode_vpos`, `mex_pack_qtangent32`, `mex_quantize_skin2_bone`, `mex_quantize_skin4_compact`, `mex_quantize_skin4_wide`, `mex_skel_build_extended`, `mex_build_mexb`). Self-emits `emit_once decode` for shared helpers.
- **`mex.text`**: backward-compatible union of `decode` and `encode` via `emit_once`, preserving all prior entry points.
- **`mflt.decode`**: inverse filter exports and helpers (`ranges_overlap`, `transpose_decode`, `vpos_decode`, `mverts_u16_decode`, `mtris_u8_decode`, `mex_filter_decode`). Standalone `emit mflt.decode` has **zero references** to any encoder function.
- **`mflt.encode`**: forward filter exports and helpers (`transpose_encode`, `vpos_encode`, `mverts_u16_encode`, `mtris_u8_encode`, `mex_filter_encode`). Self-emits `emit_once decode`.
- **`mflt.text`**: backward-compatible union of `decode` and `encode` via `emit_once`.
