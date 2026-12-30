# Model v1 (`MEX1` / `MATS`) Normative Specification

Canonical modules: `std/scene/model.hydro`, `std/scene/model_mat.hydro`, `std/scene/model_filter.hydro`, and `std/scene/model_text.hydro`. The `mex*.hydro` modules are deprecated transition shims. The wire magic `0x3158454D` (`MEX1`) and `mex 1` text header are unchanged for binary and grammar compatibility.

## 1. Scope & Design Principles

**Model v1** (`.model` preferred for both authoritative UTF-8 text and the deterministic binary container; legacy `.mex` text and `.mexb` binary extensions are accepted identically) is a universal 3D asset and GPU material exchange format designed for zero-copy runtime loading, strict validation, and direct bindless GPU consumption.

- **Single Canonical Coordinate System**: Y-up, right-handed (`+X` right, `+Y` up, `+Z` toward viewer), `1.0 unit = 1.0 meter`, Counter-Clockwise (CCW) front-face winding, `(0, 0)` top-left texture UVs, `+Y` tangent-space normal maps with explicit `bitangent_sign` in `qtangent32` bit 31. Headers carry zero axis/handedness/winding flags.
- **Explicit Refusals**: No embedded scripts or IK VMs, no raw shader source strings, no scene graphs/cameras/lights, no external URIs or path traversals (`..`, leading `/`, `\`, `:`), no serial arithmetic/range coders, and no `>= 4,096`-vertex inline ASCII dumps in `.model`.
- **Companion Formats**:
  - Textures are content-addressed **`TEX1`** (`.tex`, `std/image/tex.hydro`) assets referenced by `BLAKE3-256` hash.
  - Archive streaming pairs `model_filter`-pre-filtered `.model` payloads with **`SPK1`** (`std/storage/spk.hydro`) `64 KiB` LZ4/ZSTD chunks.

---

## 2. Container Envelope (`.model`; legacy `.mexb`)

All binary fields are **little-endian**, naturally aligned `layout=c`, with **zero implicit padding**. Every GPU-read struct (`VertexChunk`, `MeshletDesc`, `MeshletCone`, `DynamicBound`, `Vpos`, `Vattr`, `Skin2Bone`, `Skin4Compact`, `Skin4Wide`, `MorphDelta`, `BonePoseDelta`, `MaterialParams`) contains strictly 32-bit/64-bit/128-bit words (`u32`, `i32`, `f32`, `[N]f32`, `[N]u32`) — zero `u8`/`u16` fields. CPU-side metadata and packed track structs (`Header`, `RetargetEntry`, `TrackDesc`, `QuatKey48`, `EventHook`, `VisemeKey`, `MatSectionHeader`, `MaterialSlotDesc`, `TextureRef`, `TintBinding`, `LossDisclosure`) may use fixed-width `u8`/`u16` fields with explicit zero-padding invariants.

```text
Offset 0x0000 (Page 0 — Isolated Header & Section Directory):
  Header (128 B, magic="MEX1", header_crc32c, payload_blake3)
  SectionDesc[section_count] (32 B x 0..16, sorted strictly ascending by kind)
  Zero-filled padding to payload_off:
    page_shift = 14 (16 KiB standalone default)
    page_shift = 12 ( 4 KiB minimum standalone mmap)
    page_shift =  0 (inline SPK1: align16(128 + 32 * section_count))
Offset payload_off:
  16-byte aligned, disjoint, monotonically ordered section payloads
EOF == file_bytes
```

### 2.1 Asset Kinds (`Header.kind`)

| Constant | Value | Primary Sections |
| :--- | ---: | :--- |
| `KIND_ASSET` | `0` | Any coherent bundle (`VCHUNKS..REGI`) |
| `KIND_MESH` | `1` | `VCHUNKS`, `VPOS`, `VATTR`, `MVERTS`, `MTRIS`, `MDESC`, `LODS` (+ optional `VSKIN`, `VMORPH`, `MCONES`, `COLLIDER`, `MREF`) |
| `KIND_RIG` | `2` | `SKEL` (+ optional retargeting, sockets, bone-pose morphs) |
| `KIND_CLIP` | `3` | `CLIPS` (+ optional events, visemes, `MREF` to target rig) |
| `KIND_MAT` | `4` | `MATS` (+ optional `MREF` to `TEX1` hashes) |

### 2.2 Header Flags (`Header.flags`)

Unknown flag bits (`& ~0x1F != 0`) MUST be rejected with `ERR_INVAL`:
- `HDR_F_STATIC_MESH` (`1 << 0`): Rigid asset; `SEC_MCONES` allowed.
- `HDR_F_SKINNED` (`1 << 1`): Skinned asset; `SEC_MCONES` and `MLT_F_STATIC_CONE_VALID` MUST be absent.
- `HDR_F_MORPHED` (`1 << 2`): Morphed asset; `SEC_MCONES` and `MLT_F_STATIC_CONE_VALID` MUST be absent.
- `HDR_F_HAS_REGI_SRC` (`1 << 3`): Optional unmapped parametric source capsule attached (`SEC_REGI`).
- `HDR_F_FILTERED_SPK` (`1 << 4`): Sections pre-filtered with `model_filter`.

### 2.3 Canonical Section Kinds (`SectionDesc.kind`)

Section directory entries MUST be unique and sorted strictly ascending:

| Kind | ID | Description |
| :--- | :---: | :--- |
| `SEC_VCHUNKS` | `0x0001` | `VertexChunk` (`32 B`) spatial lattice origins |
| `SEC_VPOS` | `0x0002` | `Vpos` (`8 B/vert`) integer-lattice local coords + AO8 + vflags |
| `SEC_VATTR` | `0x0003` | `Vattr` (`8 B/vert`) `qtangent32` + `uv0_f16x2` |
| `SEC_VEXTRA` | `0x0004` | Optional sway + four extra UV pairs (see §3.5) |
| `SEC_VSKIN` | `0x0005` | `Skin2Bone` (`8 B`), `Skin4Compact` (`8 B`), or `Skin4Wide` (`16 B`) |
| `SEC_VMORPH` | `0x0006` | `MorphDelta` (`12 B/delta`) sparse vertex morph deltas |
| `SEC_MVERTS` | `0x0007` | Meshlet vertex references (packed `u16x2` interior or `u32` cross-chunk) |
| `SEC_MTRIS` | `0x0008` | Meshlet `u8` micro-indices (`0..63`, 4-byte padded per meshlet) |
| `SEC_MDESC` | `0x0009` | `MeshletDesc` (`32 B`) bind-pose bounds & offsets |
| `SEC_MCONES` | `0x000A` | `MeshletCone` (`4 B`, static meshes only) |
| `SEC_LODS` | `0x000B` | LOD switch thresholds & submesh ranges |
| `SEC_MATS` | `0x000C` | `MATS` unified GPU material section (`MatSectionHeader` + 5 tables) |
| `SEC_SKEL` | `0x000D` | `Bone` (`64 B`) topological hierarchy (`-1 <= parent_idx < self_idx`), plus optional `SEC_F_SKEL_HAS_IBMS_NAMES` (`1 << 5`) IBMs & UTF-8 bone name pool |
| `SEC_CLIPS` | `0x000E` | `ClipHeader` (`48 B`), `TrackDesc` (`32 B`), `QuatKey48` (`8 B`), `EventHook` (`24 B`), `VisemeKey` (`16 B`) |
| `SEC_COLLIDER` | `0x000F` | `SdfColliderDesc` (`48 B`) narrow-band `snorm16` `8^3` BrickTree SDF |
| `SEC_MREF` | `0x0010` | `ExternalRef` (`48 B`) content-addressed `BLAKE3-256` references + confined hints |
| `SEC_TEXTURES` | `0x0011` | Optional embedded `TEX1` texture table |
| `SEC_REGI` | `0x0012` | Optional unmapped parametric authoring source capsule |

---

## 3. Core Algorithms & Invariants

### 3.1 0-ULP Integer-Lattice Position Reconstruction

For a vertex in chunk `c` with `base_i32` and local `u16` offsets:
```text
g = base_i32 + i32(local_u16)          // invariant: |g_k| <= 2^24 (16,777,216)
scale_f32 = bitcast_f32((127 + grid_exp) << 23)   // grid_exp in [-63, +40]
p_model = f32(g) * scale_f32           // 0-ULP exact exponent shift, zero FP addition
```
Two vertices on opposite sides of a `VertexChunk` boundary representing the same physical point share the identical integer `g` and reconstruct the bit-for-bit identical `f32x3` position across all CPU and GPU targets.

### 3.2 `qtangent32` Packing

- Bit `31`: `bitangent_sign` (`0` → `+1.0`, `1` → `-1.0`)
- Bits `[30:29]`: `max_comp_idx` (`0..3`, omitted largest-magnitude quaternion component `>= 0`)
- Bits `[28:19]`: `c0` (10-bit unsigned mapped from `[-1/sqrt(2), +1/sqrt(2)]`)
- Bits `[18:9]`: `c1` (10-bit unsigned mapped from `[-1/sqrt(2), +1/sqrt(2)]`)
- Bits `[8:0]`: `c2` (9-bit unsigned mapped from `[-1/sqrt(2), +1/sqrt(2)]`)

### 3.3 Hamilton Largest-Remainder Skin Quantization & `O(V)` Seam-Twin Proof

- Float weights are quantized to exact integer sum `S` (`255` for `Skin4Compact`, `65535` for `Skin2Bone` and `Skin4Wide`) using Hamilton's largest-remainder method with tie-breaking by `(remainder DESC, joint_idx ASC)`.
- Zero-weight slots are canonicalized to `(joint_idx = 0, weight = 0)` and influences are sorted by `(weight DESC, joint_idx ASC)`.
- `validate` enforces that `VertexChunk` intervals contiguously and disjointly partition `[0..vertex_count)` and hashes each vertex's global integer lattice coordinate `(gx, gy, gz)` into a caller-provided open-addressed table in a single `O(V)` pass.
- When `SEC_VMORPH` is present, `vertex_count` MUST be `<= 65,536` (matching the `u16` vertex index in `MorphDelta.vertex_and_target`), and entries MUST be sorted strictly ascending by `(vertex_idx << 16) | target_idx` with `vertex_idx < vertex_count`. Seam-twin morph delta comparison uses binary search (`O(V log M + M)` total).
- Any non-`VFLAG_SPLIT_INTENTIONAL` seam-twin collision with differing skinning words or morph position deltas fails with `ERR_INVAL`.

### 3.4 Extended `SKEL` Inverse Bind Matrices & UTF-8 Bone Name Pool

- `SEC_F_SKEL_HAS_IBMS_NAMES` (`1 << 5`) is permitted **only** on `SEC_SKEL` (rejected on any other section kind with `ERR_INVAL`).
- When `SEC_F_SKEL_HAS_IBMS_NAMES` is clear, `SEC_SKEL` has exact length `bone_count * 64` (`Bone[bone_count]`, `elem_stride == 64`).
- When `SEC_F_SKEL_HAS_IBMS_NAMES` is set (`elem_count == bone_count`, `elem_stride == 64`), the section payload is laid out contiguously as:
  1. `[0 .. bone_count * 64)`: `Bone[bone_count]`
  2. `[bone_count * 64 .. bone_count * 128)`: `f32[bone_count * 16]` column-major `4×4` `inverseBindMatrices` (`64 B` per bone; every float MUST be finite — `NaN`/`±Inf` fails with `ERR_INVAL`)
  3. `[bone_count * 128 .. byte_len)`: exactly `bone_count` contiguous NUL-terminated strict RFC 3629 UTF-8 bone names (`[name_0, 0x00, name_1, 0x00, ...]`) with zero trailing unconsumed bytes after the `bone_count`-th NUL.
- Every bone `i` MUST satisfy `Bone[i].name_hash == bone_name_hash(name_i_ptr, name_i_len)`, where `bone_name_hash` is 32-bit FNV-1a (`offset_basis = 0x811C9DC5`, `prime = 0x01000193`, yielding `0x811C9DC5` for an empty name).

---

### 3.5 `VEXTRA` Sway and UV4 Streams

`SEC_VEXTRA` is optional. When present it MUST correspond to `SEC_VPOS`: `elem_count` is exactly the VPOS element count and `Header.vertex_count`, in the same vertex order. The full validator also requires `VCHUNKS` and `VPOS` when VEXTRA is present. Every section payload is little-endian; the layout below is relative to `SectionDesc.byte_off` and repeats `elem_count` times with no padding or trailing bytes for flagged streams.

| Section flag | Byte offset in each vertex | Wire data |
| :--- | :--- | :--- |
| `SEC_F_VEXTRA_SWAY` (`1 << 6`) | `0` when present | Two `f32` values (8 B), in order; no wind semantic interpretation |
| `SEC_F_VEXTRA_UV4_F32` (`1 << 7`) | `0` without sway, `8` with sway | Four `f32` `(u, v)` pairs, `uv1` through `uv4` (32 B) |
| `SEC_F_VEXTRA_UV4_F16` (`1 << 8`) | `0` without sway, `8` with sway | Four IEEE-754 binary16 `(u, v)` pairs, `uv1` through `uv4` (16 B) |

The two UV4 flags are mutually exclusive. The exact flagged `elem_stride` is `8` (sway only), `16` (F16 UV4 only), `24` (sway + F16 UV4), `32` (F32 UV4 only), or `40` (sway + F32 UV4). Flagged `byte_len == elem_count * elem_stride` exactly, including zero vertices; a flagged zero-count stream still declares its stride. For a section with **no** sway/UV4 flags, legacy data is opaque: do not infer sway, UVs, wind, or vertex color from its byte pattern or stride. A nonzero legacy stride must satisfy `byte_len == elem_count * elem_stride`; zero stride is permitted for legacy data (including opaque bytes), as in the original validator. The checked view reports that section as unsupported; it does not expose a channel pointer or decode it. Section absence is distinct from an unsupported present section and from malformed flagged streams. Generic flags such as `SEC_F_GPU_UPLOAD` do not identify a channel.

Hydro API (`std/scene/model.hydro`, `decode` region):

- `vextra_view(buf, len, out: *VextraView): i32` snapshots the header/directory and checks VPOS/header count parity, bounds, flags, and stride; it does **not** authenticate the file (call `validate` for CRC32C/BLAKE3 and full validation). It returns `OK` for known flagged streams, `ERR_ABSENT` for a missing section, `ERR_UNSUPPORTED` for valid unflagged legacy data, and `ERR_INVAL` for malformed input. The view is cleared on failure; unsupported views retain only count/stride and the unsupported encoding; absent/malformed views have distinct `uv4_encoding` values.
- `VextraView` contains `data: *const u8` (borrowed section base; null on absent/unsupported/malformed), `byte_len: u64`, `vertex_count: u32`, `stride: u32`, `sway_offset: u32`, `uv4_offset: u32`, and `uv4_encoding: u32`. `VEXTRA_OFFSET_NONE` (`0xFFFFFFFF`) marks absent channels. Encodings are `VEXTRA_UV4_NONE` (sway-only or section absent), `VEXTRA_UV4_F32`, `VEXTRA_UV4_F16`, `VEXTRA_UV4_UNSUPPORTED`, and `VEXTRA_UV4_MALFORMED`. The final `reserved` field is zero. The file must remain alive and unchanged while borrowing; the view may be passed to `vextra_unpack*` without revalidating the file.
- `vextra_borrow_uv4(view): *const f32` returns the source pointer without copying **only** for UV-only F32 (`stride == 32`, offset `0`, no sway); it returns null for every other layout (including interleaved F32) and for invalid/unsupported/absent views. The returned pointer has no extra alignment guarantee beyond the file's alignment; treat it as a byte-backed borrowed view on unaligned input. It points to eight `f32` values per vertex, ordered `u1,v1,u2,v2,u3,v3,u4,v4`; a zero-count valid view may return a one-past pointer.
- `vextra_unpack_uv4(view, out, capacity): i32` and `vextra_unpack_sway(view, out, capacity): i32` unpack to tightly packed caller-owned `f32` storage. UV4 writes eight floats per vertex (`u1,v1,...,u4,v4`); sway writes two floats per vertex. F16 converts IEEE-754 binary16 to binary32; F32 and sway preserve the source bits, including nonfinite representations. `capacity` is a count of **f32 elements**, not bytes; insufficient capacity returns `ERR_NOSPACE` before any write. A missing channel returns `ERR_ABSENT`; unsupported/malformed views retain their respective statuses.
- `vextra_unpack(view, sway_out, sway_capacity, uv4_out, uv4_capacity): i32` optionally unpacks both channels and preflights both before either write. Pass null and capacity zero to skip a channel; a requested absent channel returns `ERR_ABSENT`. All unpackers preserve vertex order and never reorder or reinterpret a channel.

---

## 4. Unified GPU Material Contract (`MATS`)

`SEC_MATS` (magic `"MATS"` / `0x5354414D`, version `1`) begins with a `64 B` `MatSectionHeader` anchoring five aligned tables:
1. `MaterialSlotDesc[]` (`32 B`, 8-byte aligned)
2. `MaterialParams[]` (`128 B`, **16-byte aligned**, zero `u8`/`u16` fields)
3. `TextureRef[]` (`48 B`, 8-byte aligned, referencing `TEX1` `BLAKE3-256` hashes)
4. `TintBinding[]` (`32 B`, 8-byte aligned)
5. `LossDisclosure[]` (`32 B`, 8-byte aligned)

`validate_mats` enforces:
- Strictly monotonic, non-overlapping table intervals: `64 <= slots_off`, `slots_off + slots_bytes <= params_off`, `params_off + params_bytes <= tex_refs_off`, `tex_refs_off + tex_refs_bytes <= tints_off`, `tints_off + tints_bytes <= losses_off`, `losses_off + losses_bytes <= len`.
- `MATS_F_HAS_LOSS_TABLE` parity with `loss_disclosure_count > 0`.
- All floats in `MaterialParams` and `TintBinding` are finite (rejects `NaN`/`±Inf`).
- `roughness_factor` and `clearcoat_roughness` in `[0.04, 1.0]`.
- `metallic_factor`, `ao_strength`, `alpha_cutoff`, `clearcoat_factor`, `transmission_or_fresnel` in `[0.0, 1.0]`.
- `ior >= 1.0`, `diffuse_scale_linear >= 0.0`, `shading_model <= 5`.
- Every `tex_bindless_idx[i]` is either `0xFFFFFFFF` (`BINDLESS_UNBOUND`) or satisfies `(idx >> 24) <= 254` and `(idx & 0x00FFFFFF) <= 0x00FFFFFE`.
- No duplicate `TextureRef.slot_index` within any material's texture reference range; valid `blend_src_factor`/`blend_dst_factor` (`<= 18`), `tint_channel_mask <= 0x0F`, NUL-terminated `name_str_off` (when non-zero), and in-bounds `detail_str_off + detail_str_len <= len`.
- Zero unknown flag bits in every header and descriptor.

### 4.1 Generalized Multi-Layer Material Blending (`MAT_F_LAYER_BLEND`)

When `MAT_F_LAYER_BLEND` (`1 << 12`) is set in `MaterialParams.material_flags`, the bindless texture slots carry a generalized multi-layer blend contract (while `MaterialParams` remains exact `128 B`):
- `TEX_SLOT_ALBEDO (0)`: Layer 0 Albedo (sRGB, e.g. `BC7`).
- `TEX_SLOT_AUX_TSEQ (7)`: Layer 1 Albedo (sRGB, e.g. `BC7`).
- `TEX_SLOT_TINT_MASK (4)`: Linear Blend Mask (`R` channel in `[0, 1]`, linear color space, e.g. `BC4` or `RGBA8`).
- `TEX_SLOT_DETAIL_COAT (5)`: Optional Macro Detail Overlay (evaluated as `MODULATE2X` when `MAT_F_MODULATE2X` is also set).
- `TEX_SLOT_NORMAL (1)` / `TEX_SLOT_MRAO (2)`: Optional Layer 0 / Layer 1 tangent-space normals (linear, e.g. `BC5`).

---

## 5. Reversible Pre-Filter (`model_filter`)

`encode` / `decode` provide bit-exact reversible pre-filtering for `SPK1` chunk compression:
- `SEC_VPOS`: 4-lane `u16` wrapping delta + 8-plane byte transpose.
- `SEC_VATTR`: 8-plane byte transpose.
- `SEC_MVERTS`: sequential `u16` wrapping delta + 2-plane byte transpose.
- `SEC_MTRIS`: sequential `u8` wrapping delta.

---

## 6. Authoritative `.model` Text Grammar (Tier 1 & Tier 2; legacy `.mex`)

- **Encoding**: UTF-8 without BOM (BOM → `ERR_SYNTAX`). `LF` and `CRLF` accepted; bare `CR` rejected (`ERR_SYNTAX`).
- **Header**: Mandatory `mex 1` (the unchanged wire grammar), `units m|cm|mm`, `coords y-up right-handed`.
- **Acyclic References**: `@name` MUST reference a lexically earlier top-level declaration (`ref`, `material`, `mesh`, etc.); forward/undefined/cyclic references fail with `ERR_INVAL`.
- **Two-Tier Geometry Rule**: Inline `v`/`tri` statements are permitted only for `< 4,096` total vertices (`>= 4,096` → `ERR_LIMIT`). Heavy streams MUST live in `.model` payloads referenced via `ref <name> blake3:<64-hex> [hint "<confined-rel-path>"]`.
- **Canonical Floats**: `NaN`/`±Inf` rejected (`ERR_RANGE`); writer canonicalizes `-0.0` to `0`.

---

## 7. Security & TOCTOU Validation Contract

1. **Snapshot-Before-Validate**: `validate` and `validate_mats` copy headers and section directories into private memory before inspecting any field (safe against both TOCTOU races and unaligned input buffers).
2. **Full-File Cryptographic Integrity**: `header_crc32c` (Castagnoli CRC32C over `[0x00..0x80)` with field zeroed) and `payload_blake3` (`BLAKE3-256` over **`[0x80..file_bytes)`**, covering `SectionDesc[]`, Page-0 padding, and all section payloads, compared in constant time via `ct_eq`) authenticate 100% of the container with zero unauthenticated bytes. All Page-0 and inter-section alignment padding bytes MUST be `0x00`.
3. **Strict Bounds & Fixed Strides**: Every fixed-stride section kind enforces its exact normative `elem_stride` (`!= 0`), `Header` counts match actual section element counts, vertex attribute/skin/morph sections require `VCHUNKS`, all arithmetic is overflow-checked against `file_bytes`, and `MREF` hints refuse `..`, leading `/`, `\`, `:`, and control characters.

---

## 8. Pay-for-What-You-Use Library Regions (`decode` / `encode` / `text`)

`std/scene/model.hydro` and `std/scene/model_filter.hydro` expose three regions so callers only link the surface they use; importing a module emits 0 bytes until a region is emitted:

- **`model.decode`**: shared math, UTF-8, CRC32C, alignment, and section-stride validation helpers plus all read/validate exports (`decode_pos`, `unpack_qtangent32`, `skel_read_ibm`, `skel_read_name`, `find_section`, `vextra_view`, `vextra_borrow_uv4`, `vextra_unpack{,_uv4,_sway}`, `validate`). Standalone `emit model.decode` has **zero references** to any encoder/builder function.
- **`model.encode`**: all encode/quantize/build exports and encoder-only helpers (`encode_vpos`, `pack_qtangent32`, `quantize_skin2_bone`, `quantize_skin4_compact`, `quantize_skin4_wide`, `skel_build_extended`, `build`). Self-emits `emit_once decode` for shared helpers.
- **`model.text`**: backward-compatible union of `decode` and `encode` via `emit_once`, preserving all prior entry points.
- **`model_filter.decode`**: inverse filter exports and helpers (`ranges_overlap`, `transpose_decode`, `vpos_decode`, `mverts_u16_decode`, `mtris_u8_decode`, `decode`). Standalone `emit model_filter.decode` has **zero references** to any encoder function.
- **`model_filter.encode`**: forward filter exports and helpers (`transpose_encode`, `vpos_encode`, `mverts_u16_encode`, `mtris_u8_encode`, `encode`). Self-emits `emit_once decode`.
- **`model_filter.text`**: backward-compatible union of `decode` and `encode` via `emit_once`.
