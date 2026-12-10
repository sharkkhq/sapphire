# Reusable PBR Material Format (`.kmat`) & glTF 2.0 / GLB 2.0 Library

Sapphire provides two freestanding Layer 0/1 graphics libraries built directly on top of Sapphire's reusable stdlib (`std/parse.asm`, `std/json.asm`, and `std/gfx/math3d.asm`), with zero OS dependencies, zero heap allocations, 0 bytes emitted on `import`, and 100% machine-verified contracts (`sapphire advise --contracts`):

- **`std/gfx/material.asm`** — Reusable 64-byte GPU-uniform-aligned PBR metallic-roughness material (`MaterialPbr`), binary `.kmat` container pack/parse, human-readable text `.kmat` parser (via `std/parse.asm`), and GGX + Schlick Fresnel shading (`8` contracts in `region text, requires=asimd`; Layer 0 constants/structs are dual-arch `aarch64`/`x86`, Layer 1 routines are AArch64).
- **`std/gfx/gltf.asm`** — Dedicated freestanding glTF 2.0 & GLB 2.0 parser (via `std/json.asm`'s zero-memory streaming cursor), hierarchical node transform & normal-matrix resolver (via `std/gfx/math3d.asm`), geometry extractor, and direct Adreno A7xx hardware 3D vertex baker (`16` contracts in `region text, requires=asimd`; Layer 0 constants/structs are dual-arch `aarch64`/`x86`, Layer 1 routines are AArch64).

> **Required region emits**: Programs calling `std/gfx/material.asm` must also emit `prs.text` + `prs.text_fp`; programs calling `std/gfx/gltf.asm` must emit `prs.text`, `prs.text_fp`, `json.text`, `json.text_fp`, `m3d.text`, `mat.text`, and `gltf.text`. See [`docs/json-and-parse.md`](json-and-parse.md) for the underlying parsing libraries.

---

## 1. Reusable Material Format (`std/gfx/material.asm`)

### `MaterialPbr` Layout (64 bytes = 4 × `vec4`, 16-byte GPU uniform aligned)

Maps 1:1 to both glTF 2.0 `pbrMetallicRoughness` and GPU constant/UBO/SSBO buffers:

| Offset | Fields | Type | Default (`mat.init_default` / glTF) |
| :--- | :--- | :--- | :--- |
| `+0` | `base_r, base_g, base_b, base_a` | `f32 × 4` | `1.0, 1.0, 1.0, 1.0` |
| `+16` | `emissive_r, emissive_g, emissive_b, metallic` | `f32 × 4` | `0.0, 0.0, 0.0, 0.0` (`1.0` in glTF) |
| `+32` | `roughness, ao_strength, alpha_cutoff, ior` | `f32 × 4` | `0.5` (`1.0` in glTF), `1.0, 0.5, 1.5` |
| `+48` | `flags, base_color_tex, mr_tex, normal_tex` | `u32 × 4` | `0, 0xffffffff, 0xffffffff, 0xffffffff` |

- `flags` bitfield:
  - bit `0`: `MAT_FLAG_DOUBLE_SIDED`
  - bit `1`: `MAT_FLAG_UNLIT` (`KHR_materials_unlit`)
  - bits `3:2`: `alpha_mode` (`0 = OPAQUE`, `1 = MASK`, `2 = BLEND`)
  - bits `4..6`: `MAT_FLAG_HAS_BASE_TEX`, `MAT_FLAG_HAS_MR_TEX`, `MAT_FLAG_HAS_NORMAL_TEX` (enforced coherent with `!= MAT_TEX_NONE` by `mat.validate`).

### Binary `.kmat` Container

A compact little-endian material library container (`16 + count * 64` bytes):

- `KmatHeader` (16 bytes): `magic = "KMAT"` (`0x54414d4b`), `version = 1` (`u16`), `flags = 0` (`u16`), `count` (`u32`), `reserved = 0` (`u32`).
- Followed by `count` tightly packed 64-byte `MaterialPbr` records.
- Packed via `mat.pack_kmat(dst, dst_cap, mats*, count) -> bytes` and unpacked via `mat.parse_kmat(src, src_len, mats_out*, max_mats) -> count|-1` (alignment-safe, validates every record for NaN/Inf, range, and flag coherence).

### Human-Readable Text `.kmat`

Line-oriented `key = value` text format (`#` comments, LF or CRLF, scientific notation floats):

```ini
# Reusable Sapphire PBR material (.kmat)
base_color   = 0.14 0.82 0.56 1.0
emissive     = 0.01 0.04 0.03
metallic     = 0.35
roughness    = 0.30
ao           = 1.0
ior          = 1.52
alpha_mode   = opaque     # opaque | mask | blend
alpha_cutoff = 0.5
double_sided = false
unlit        = false
base_color_tex = none     # u32 texture index or none
```

Parsed into `MaterialPbr` via `mat.parse_text(src, src_len, mat_out*) -> 1|0`.

### Surface Shading (`mat.shade_lit`)

`mat.shade_lit(mat*, nrm3*, view3*, light3*, vcol4_or_null, out_rgba4*)` evaluates GGX microfacet NDF + Smith-Schlick geometry + Schlick Fresnel (`(1 - V·H)^5` without `powf`/`expf`) + diffuse/ambient + emissive, clamping roughness to `>= 0.04`, flipping backfacing normals when `MAT_FLAG_DOUBLE_SIDED` is set, and bypassing lighting when `MAT_FLAG_UNLIT` is set.

---

## 2. Freestanding glTF 2.0 / GLB 2.0 Library (`std/gfx/gltf.asm`)

- **Caller-owned `GltfAsset` (8,368 bytes)**: Zero internal heap allocation (`32` bufferViews, `64` accessors, `16` `MaterialPbr` materials, `16` meshes, `32` primitives, `32` hierarchical nodes).
- **Entry points**:
  - `gltf.parse_glb(glb_ptr, glb_len, asset*) -> 1|0`: Validates the 12-byte GLB 2.0 header (`"glTF"`, `version == 2`), JSON chunk, optional BIN chunk, and safely skips unknown trailing chunks per glTF 2.0 §4.4.
  - `gltf.parse_json(json_ptr, json_len, bin_ptr, bin_len, asset*) -> 1|0`: Standalone `.gltf` JSON + separate binary buffer slice.
  - `gltf.node_local_matrix(asset*, node_idx, out_mat4*) -> 1|0` and `gltf.node_world_matrix(asset*, node_idx, out_mat4*) -> 1|0`: Resolves explicit `matrix` or `T * R(quat) * S` across arbitrary acyclic parent chains.
  - `gltf.extract_primitive(asset*, prim_idx, verts_out*, max_verts, idx_out*, max_idx, out_nv_ni*) -> 1|0`: Extracts `POSITION`, optional `NORMAL`, `TEXCOORD_0` (`f32`/`u8n`/`u16n`), `COLOR_0` (`VEC3`/`VEC4` `f32`/`u8n`/`u16n`, default white), and expands `u8`/`u16`/`u32` (or sequential) indices into `u32[]` with strict bounds and primitive-restart sentinel rejection.
  - `gltf.bake_adreno_vertices(verts_in*, count, mat_or_null*, model_mat_or_null*, cam_pos3*, light_dir3*, out_32b*) -> 1|0`: Transforms positions by `model_mat`, transforms normals by the 3×3 cofactor (inverse-transpose) matrix, shades via `mat.shade_lit`, and outputs 32-byte `AdrenoVertex` records directly consumable by `std/gpu/adreno/gfx.asm`.

## 3. Freestanding Image Codec & Procedural Textures (`std/gfx/image.asm`)

Zero-dependency Layer 1 RGBA8 image library (`5/5` contracts PROVEN in pure-scalar `region text`, Layer 0 constants/structs dual-arch `aarch64`/`x86`, Layer 1 routines dual-arch via `std/gfx/image_abisysv_x64.asm`, 0 bytes emitted on import, preserves `x18`):

- `img.encode_qoi(rgba*, w, h, dst*, dst_cap) -> bytes|0` & `img.decode_qoi(src*, src_len, rgba*, dst_cap, ImageInfo*) -> 1|0`: Lossless QOI (Quite OK Image) encoder/decoder implementing all 6 opcodes (`RUN`, `INDEX`, `DIFF`, `LUMA`, `RGB`, `RGBA`).
- `img.decode_tga(src*, src_len, rgba*, dst_cap, ImageInfo*) -> 1|0`: Truevision TGA 24-bit BGR & 32-bit BGRA decoder supporting uncompressed (type 2) and RLE (type 10), bottom-up and top-down origins.
- `img.generate_checker(rgba*, w, h, cell, col_a, col_b) -> 1|0` & `img.generate_pbr_tile(rgba*, w, h) -> 1|0`: Procedural RGBA8 textures for GPU texturing.

## 4. Live Hardware Proofs

- `examples/gpu/adreno_gltf_render.asm` (Linux WSL2 `/dev/dxg`): Parses a 2-mesh, 3-node hierarchical GLB 2.0 scene (`SceneRoot -> GemNode + PedestalNode`), applies a round-tripped `.kmat` emerald-chrome material override to the pedestal, and renders both meshes in a single PM4 submission with `TILE6_3` Z32 depth on live Qualcomm Adreno X1-85 silicon.
- `examples/gpu/adreno_hw_tex_pbr.asm` (Linux WSL2 `/dev/dxg`): Generates a 64×64 procedural PBR tile, QOI-encodes and decodes it directly into Adreno GPU VRAM, and renders a rotating 3D cube using live Adreno A7xx `TPL1` hardware bilinear texture sampling (`sample2d`) + per-pixel fragment PBR shading.
- `examples/gpu/adreno_gltf_viewer_win.asm` (Native Windows 11 ARM64 PE32+ `.exe`): Standalone Windows glTF 2.0 + `.kmat` + QOI + Adreno `TPL1` hardware-textured PBR turntable viewer rendering directly to native Win32 BGRA8 (`color_swap = 1`) via zero-copy `StretchDIBits` (`SPACE` pause, `ESC` exit, `--snapshot <path.ppm>` headless verification).
- `examples/gpu/amd_hw_tex_pbr.asm` & `examples/gpu/amd_pbr_viewer.asm` (Linux DRM `/dev/dri/renderD*`, AMD RDNA 2): Hardware bilinear texture sampling + per-pixel PBR shading using the same portable `shader vertex`/`shader fragment` source lowered via `emit ... as amd_rdna2` / `emit ... as gpu.target` with zero-copy Wayland DMA-BUF / X11-SHM swapchain presentation.
