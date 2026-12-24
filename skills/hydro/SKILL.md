---
name: hydro
description: Write, type-check, and compile Hydro systems language programs (`.hydro`) and GPU shaders to contract-proven portable Sapphire assembly using `./hydro`. Use when authoring or debugging `.hydro` files, Hydro-to-`.asm` FFI, or `tools/hydro/`.
---

# Hydro Language (`./hydro`)

Lua-inspired explicit systems language compiling to deterministic, byte-identical, contract-annotated portable Sapphire `.asm` across all 6 ABIs.

## CLI Workflows

```bash
hydro api     <in.hydro|-> [--filter <q>] [--json] [-I <dir>] [-S <dir>]  # inspect typed structs/sizes/enums/functions/consts
hydro check   <in.hydro|-> [--json] [-t portable|sysv_x64|aapcs64|darwin_a64|darwin_x64|win64_x64|win64_a64] [-I <dir>] [-S <dir>]
hydro compile <in.hydro|-> -o <out.asm> [--reproducible] [-t <target>] [-I <dir>] [-S <dir>]
hydro lex|parse <in.hydro|-> [-o <out>]

# Full prove + assemble pipeline (query .asm FFI signatures via `sapphire inspect api --search <sym>` / `sapphire inspect api <mod.asm>`)
hydro compile app.hydro -o app.asm && sapphire check --profile strict --target sysv_x64,aapcs64 --json app.asm
sapphire build --target sysv_x64 app.asm -o app
```

## Implemented Language Surface
- **Types:** `u8..u64`, `i8..i64`, `usize`, `isize`, `bool`, `f32`, `f64`, fixed SIMD vectors (`f32x2..4`, `i32x2..4`, `u32x2..4` with `.xyzw`/`.rgba`/`0`/`1` swizzles & `dot`/`min`/`max`/`clamp`), `*T`, `*const T`, `[N]T`, `struct` (`layout=c` default, or `struct Name, packed`), `union` (offset-0 overlapping, single-field zero-rest literal), `enum` + `match`/`when`, `type` aliases, typed function pointers (`function(T1, T2): R`).
- **Control & memory:** `if`/`elseif`/`else`, `while`, `for i in a ..< b do`, `defer` (LIFO zero-heap on block exit/`return`/`break`/`continue`), `const if`/`const for`, `const assert(sizeof(T) == ...)`, `namespace`, `:method`, `pin rt: *T @ sysv_x64:r15, aapcs64:x28`.
- **Systems & FFI:** `bswap*`, `clz*`, `ctz*`, `popcnt*`, `mmio_*`, `fence_*`, `atomic_*`, `asm portable (...)`, direct `.hydro` & `.asm` (`// hydro: function ...`) imports. Query `.asm` FFI signatures instantly via `sapphire api <mod.asm>`.
- **GPU Shaders:** `shader compute|vertex|fragment`, `texture <name>: texture2d @ <slot>`, stage I/O (`in_pos`/`in_col`/`in_uv`/`instance_id`/`prim_id`/`varyings`/`clip_pos`/`mrt0..3`), `mrt`, `sample2d`, `bary`/`bary_last`, `ddx`/`ddy`.

Reflect checked shader declarations in host expressions with `shaderName.resource_SLOT` (texture or buffer) and `shaderName.uniform_BASE`, `_WORDS`, `_END` (exclusive dwords). Use the declaration before constant references. Imported Hydro shaders also support `module.shaderName.resource_SLOT`.

## Bifrost scenes

For opt-in effects see [Bifrost](../../docs/bifrost.md): `standard_vs` + `physical_fs` for linear GGX, `clusters.asm` for perspective light lists and `set_shadow` after `shadow_record` (spot) and/or `shadow_record_atlas` (directional). For simultaneous reception supply separate `Maps.shadow` and `Maps.atlas` textures plus `Maps.cascades` metadata and six descriptor slots. For multiple directional owners, fit `ShadowCascadeOwner` slices per enabled caster, size metadata with `shadow_cascade_owner_rows`, and call `shadow_record_cascade_owners` before packing lights (clustered only). For multiple spots use `shadow_record_spots` and `Maps.spots` (5 x enabled caster count RGBA32F, seven slots); repack and record in the same light order. Use `environment.asm` for directional GGX plus prefiltered HDR lighting. Feed `motion.asm` vectors (rigid, paired `DeformVertex` positions or two instance maps) to `post_vs` + `temporal_fs`; capture transforms after packing, reset on cuts. `gpu_particles.asm` uses `CAP_INLINE_COMPUTE`; expand billboards before the pass and draw indexed inside it. For transparency supply `sort_pipe` from `particle_sort_cs`; add `tile_pipe` from `particle_tile_cs` on `CAP_WORKGROUP_SHARED` devices to fuse local merges. `compact_pipe` from `particle_compact_cs` requires `CAP_DEVICE_DRAW_COUNT` and preserves source-slot picks. To pack simulation slots instead, call `record_pack` with `particle_pack_cs` and `pack_bytes(gp.count)` disjoint GPU scratch bytes. On `CAP_WORKGROUP_SHARED` add `particle_scan_tile_cs` via `record_pack_tiled`. Both paths publish the grid for `record_indirect` (`CAP_DEVICE_GRID | CAP_DISPATCH_INDIRECT`, graphics or compute queue; fence between queues). Use `BILLBOARD_PICK_ID` across repacking. For directional shadows fit with `shadow_fit_cascades` using tile width, then `shadow_record_atlas` with a square `ShadowMap` and a writable 4 x count RGBA32F texture. Set one directional light's `cast_shadow` before packing and use `scene:bind_forward` with `ForwardMaps.shadow` and `.cascades` for automatic reception. Wait on the submitted fence before `sync` or `destroy`. For `USAGE_STORAGE`, use `storage_image` for R32U/R32F/RGBA32F and index `[u32]`/`[f32]`/`[f32x4]` by `y * image.stride + x`. Raw `storage_view` uses `pitch / 4` words. For GPU buffers targeting multi-level textures check `USAGE_MIP_WRITE`, then use `transfers.record` with byte pitch and barrier before sampling. Zero-initialize `Pipelines`; RDNA2/3 `image_words` and `image_vectors` consume 48 bytes per record from a separate writable `descriptors` buffer cursor. For custom compute shaders use `image_store(texture_name, x, y, value)` with u32 coordinates and scalar or four-lane u32/f32 values. Bind the texture table at `Dispatch.buf_va[3]` and keep it immutable until the fence.

Use `ergo.ui_dashed_polyline` for continuous phased strokes, `ergo.terrain_height` for checked mesh-surface queries, and `ergo.PARTICLE_BACK_TO_FRONT` for transparent billboards with a readable index buffer. Sorting leaves simulation and pick IDs intact.

For TEX assets, `tex_load_memory` decodes directly when the native linear mip layout matches. Supply codec scratch even then; budget staging for pitch differences, tiling or conversion. `pack_load_tex` also needs room for compressed entries after unpacking.

For [custom Hydro materials](../../docs/bifrost.md), supply caller-owned `SetupDesc.pipelines` and `pipeline_count`, then assign `Material.programs` a stable immutable `ShaderPair`. Keep the pair and code alive through close. `Scene.set_detail_levels` and `Scene.set_occluders` borrow their arrays. Use `ui_atlas_batch` for ordered sprites, `ui_tilemap` for visible grid cells and `ui_polyline` or `ui_bezier` for joined strokes. Supply one scratch `UiPoint` per curve sample. Emit `ergo.anim` for seeded particles; step once per simulation tick, then build camera-facing billboards per view. Use `ergo_canvas.asm` for retained clipped groups, local hit tests and `SpriteClip` animation (`animate_sprite` takes elapsed ticks, frame ends are exclusive), `ergo_graph.asm` for caller-owned pass scheduling and `terrain_geometry` for heightfields. Multi-light shaders need the actual packed width and `LIGHT_TEX_ROWS` nearest-sampled rows. Use `bind_forward_maps` with `ForwardMaps` for transforms, shadows, lights and cascade rows (four slots). Set `cast_shadow = 1` on one spotlight, call `shadow_record` before color, and bind its R32F map at slot 1 with `MAT_FLG_SHADOW_MAP` on `standard_multilight_fs`. Use `node_set_instance_map` with `standard_inst_vs` to share world transforms between color and depth.

Use `std/bifrost/scene.asm` for scene types and `std/bifrost/ergo_setup.asm` for automatic setup. Supply a `SetupDesc` with shader library, dimensions, arena and swap slots. Keep a zeroed `RendererSetup` at a stable address, check `:open`, `renderer:render` and `:close`, and emit `runtime` in the host. See `examples/gpu/bifrost_three_demo.hydro`. Leave window and presenter unset for offscreen rendering. In Ergo texture creation descriptors, zero selects automatic filtering (nearest for point-only formats); use `ergo.NEAREST_FILTER` for nearest, not Core's zero-valued `bt.FILTER_NEAREST`.

## Critical Footguns
1. **Strict typing:** No implicit conversions or truthiness — `if`/`while` require `bool`, casts need explicit `as`, bitwise ops mixed with comparisons must be parenthesized (`(x & 1) ~= 0`).
2. **No array decay, slices, or `(`-leading LHS:** Pass `&arr[0]` + explicit `(ptr, len)` pairs. Bind cast pointers before LHS indexing (`local arr = p as *u32; arr[i] = v`, not `(p as *u32)[i] = v`).
3. **Calls & returns:** Max **6 GP args** (max 4 direct on `win64_x64`); pass structs/arrays by `*T`/`*const T`. Functions return 0–2 scalars/pointers/enums (`local v, _ = f(...)` — cannot silently drop a 2nd return, and 2-return forwarding requires `local a, b = f(...); return a, b`); `export "c"` / `extern "c"` allow 0–1 return.
4. **Visibility & regions:** Unexported items are private; exported signatures cannot mention private types. Put code in `region text ... end` and keep `module_version M, m, p` top-level outside regions. When linking compiled `.hydro` `.asm` modules, compile dependencies first and `emit` both `mod.text` and (if string literals exist) `mod.rodata`.
5. **Division semantics:** Integer `/` and `%` never trap (`x/0 == 0`, `INT_MIN/-1 == INT_MIN`); `const` `/` and `%` are unsigned 64-bit.
6. **Outdated docs warning:** Ignore older "unimplemented" banners in `docs/hydro-*.md` — all features listed above are implemented in `./hydro`.
