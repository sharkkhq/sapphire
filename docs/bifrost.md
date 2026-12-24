# Bifrost rendering capabilities

Use [Ergo](../std/bifrost/ergo.asm) for rendering, [Core](../std/bifrost/bifrost.asm) for explicit work, and [static](../std/bifrost/static.asm) for a fixed target. Drivers own native encoding. A shader target, a hardware feature and an operation usable through a driver are three different things.

See the [Core contract expansion plan](bifrost-core-plan.md) for proposed changes, implementation order and verification gates. This page describes current behavior.

## Engine coverage

The middle column names usable Bifrost paths, including opt-in modules. The last column lists missing integration or capabilities to check before depending on them; it is not a claim about what the silicon can do.

| Area | Available in Bifrost | Not automatic or not covered |
| --- | --- | --- |
| 2D composition | Retained clipped hierarchy, hit testing, ordered quad batches, atlas regions, variable-duration sprite animation across pages, viewport-culled tilemaps, tint, flip, scale, pivot rotation, scissors, three/nine-slice, overlay passes | Tilemap streaming, arbitrary masks |
| Vector drawing | Gradients, borders, rounded rectangles, shadows, discs, solid and dashed polylines, quadratic and cubic Bezier strokes | General path fills, antialiased stroke joins |
| Text | R8, SDF and MSDF glyph quads | Shaping, layout, fallback and atlas management remain upstream |
| Scene and cameras | Hierarchy, transforms, layers, perspective, orthographic, reverse Z, orbit, projection and rays | Stereo/multiview, camera rigs and camera-relative large worlds |
| Geometry | Heightfields, procedural meshes, submeshes, static merging, dynamic streams, instancing, indirect lists and distance detail levels | Automatic merging of arbitrary materials, meshlets, streaming terrain |
| Visibility | Sphere/frustum tests, opaque blocker volumes, sorted transparency, CPU/compute frustum compaction | Depth-pyramid occlusion, hardware visibility queries, spatial acceleration and LOD hysteresis |
| Interaction | Object IDs, MRT or separate picking, ray/sphere and ray/box tests | Triangle acceleration structures, asynchronous pick queues |
| Materials | Basic, standard, linear GGX, textured variants, alpha cutout, per-stage uniforms, custom Hydro pairs, cached pipelines | Material graph compiler, reflection-driven binding and hot reload |
| Lighting | Ambient, directional, point, spotlight cones, forward and clustered light textures, directional and projected spotlight PCF, simultaneous clustered spotlight and directional cascade owners, instance-map casters, directional cascade fitting, atlas recording and automatic forward receivers, HDR image-based lighting | Point shadows, area lights and dynamic probes |
| Motion | Clips, mixer, quaternion transforms, dense and sparse morph targets, CPU skinning, packed joint matrices, CPU and compute particle updates, stable GPU simulation packing, workgroup scans and device-sized simulation steps, GPU-resident billboards with stable depth sorting and draw compaction, host point and instance outputs | Automatic GPU skinning selection, morph tracks |
| Assets | OBJ, GLB, MEX, packed texture adapters, mip generation/upload, texture cache | Background streaming, virtual textures, full glTF extension coverage |
| Frame effects | Render graph scheduling and transient planning, offscreen targets, fog, sky, HDR, bloom, blur, tone mapping, FXAA, four-tap resolve, rigid, deformed and instanced motion vectors, motion-reprojected temporal resolve, lens shader, custom passes | Asynchronous graph submission, native multisample attachments, SSAO and reflections |
| Shader stages | Hydro vertex, fragment and compute; compile-time binding reflection, varyings, MRT, 2D/3D texture sampling, derivatives, workgroups, barriers, atomics, portable IR and native lowering | Not every instruction is available on every target. Native `image_store` requires RDNA2/3 and a fixed table; no tessellation, mesh or ray pipeline contract |
| Execution | Buffers, textures, slabs, commands, copies, fills, barriers, queues, fences, timestamps, swapchains | Backend-specific restrictions on copying, formats, synchronization and presentation; no universal sparse residency contract |
| Diagnostics | Debug lines/points, GPU profiler, frame hashes, SIM, VAPOR, Defogger and packet tests | Per-device silicon coverage is separate from cross-compilation |

## Hydro application paths

Start with [the scene demo](../examples/gpu/bifrost_three_demo.hydro). `RendererSetup` borrows the supplied window, storage and programs. Keep it at a stable address through `:close()`. The host emits `ergo_setup.runtime`. Offscreen rendering needs no window or presenter.

### Authoring a material

Declare `export shader vertex` and `export shader fragment` with a shared varying type. See [basic_vs/basic_fs](../std/bifrost/shaders.hydro) for the minimal pair and [the shader specification](portable-gpu-shaders.md) for target metadata. Compile the Hydro module with `./hydro compile --reproducible my.hydro -o my.asm`. Emitting a stage is explicit; importing the module alone emits no code.

Hydro host code can read `particle_step_cs.particles_SLOT` and `particle_step_cs.u_WORDS` directly. Texture/buffer slots and uniform `_BASE`, `_WORDS` and exclusive `_END` are read-only integers in dword units for uniforms. Use them after header resolution. A Hydro import adds the module prefix. Sapphire consumers use `s<shader name length>_<shader>_<binding>_<suffix>` (for example `s10_reflect_fs_normal_SLOT`). No runtime reflection table is required.

Use `SetupDesc.pipelines` and `pipeline_count` to supply `PsoEntry` storage. Setup creates pipelines on demand, reuses them across frames and retires them after draining the swapchain. A custom-only scene can omit `SetupDesc.shaders`. A material without an explicit pair then needs an explicit pipeline. Without cache storage, supply the usual complete basic/standard library.

```hydro
local pair: three.ShaderPair = { vertex = vertex_program, fragment = fragment_program }
local paint: three.Material
three.material_basic(0xff8040, &paint)
paint.programs = &pair
local mesh = scene:add_mesh(&geometry, &paint)
```

The pair is an immutable cache identity: share one stable address across meshes and keep the pair and code alive until cache destruction. The material's blend, topology, cull and depth settings still apply. A custom MRT shader must produce its own picking output. An explicit pipeline takes precedence. Cache exhaustion returns `ERR_OOM`, not a substitute shader.

For a relocatable host table, emit consecutive `bt.Program` records with each `code_ptr` relative to **its own field** (`qword label - $`). Call `bind_programs(destination, table, count)` once with disjoint arrays of at least `count` records. This preserves stage metadata, including compute local sizes and buffer counts. Examples: [native graphics](../examples/gpu/bifrost_three_demo.asm), [portable IR](../tests/test_bifrost_three_cpu.sh), [compute](../tests/test_bifrost_cpu.sh).

### Visibility and batching

- `scene:set_detail_levels(mesh, levels, count)` borrows a strictly increasing list of positive world-space distances and replacement geometries. At each threshold the new level applies. Color and picking use the same camera selection; shadow casters retain the original geometry. Detach with `nil, 0` before releasing storage.
- `scene:set_occluders(volumes, count)` borrows world-space spheres **inside opaque geometry**. Update them when the geometry moves or disappears. A zero layer mask means all cameras. An enclosing mesh bound is not a solid occluder. Tests are linear in the supplied blocker count per surviving mesh. Independent instances and unknown radii bypass sphere rejection. Custom camera matrices disable blocker tests.
- `ui_sprite_batch`, `ui_atlas_batch` and `ui_polyline` preserve painter order. Bind the page first. Atlas source rectangles and insets are in texels; destination coordinates are in pixels. Use unit scale and white tint for an unmodified sprite. A run can join the preceding texture/scissor batch. Capacity failure emits no partial run. See [pixel and capacity cases](../tests/test_bifrost_ui2d_live.sh).
- `ui_tilemap(&batch, &page, &grid)` reads row-major tile IDs. `TILE_NONE`, out-of-range IDs and empty atlas regions skip drawing. The half-open viewport culls whole cells; use a scissor for exact clipping. Only intersecting rows and columns are scanned.
- `ui_dashed_polyline(&batch, &stroke)` takes a `UiDashedPolyline` with alternating dash and gap lengths in pixels. Odd patterns repeat twice; signed `phase` offsets the pattern across corners. Zero entries are allowed, but a nonempty pattern must have a positive sum. Capacity failure writes nothing.
- `ui_bezier(&batch, &stroke, scratch, samples)` takes three or four `UiPolyline` control points. Provide `samples` writable `UiPoint`s (at least two, including endpoints). The sampled stroke uses the same joins and capacity rules as a polyline.

### Particles

Emit `ergo.anim`. Initialize a `ParticleSystem` with `particle_system_init(&system, storage, capacity, seed)`. Spawn individual particles or use a `ParticleEmitter` for bursts or continuous emission. Burst and rate calls return `(status, spawned)`; `ERR_OOM` means only the available slots were filled. Rate emission retains fractional credit, not a backlog. `particle_system_step` applies gravity and drag and compacts survivors in birth order.

`particle_build_billboards` needs four vertices and six indices per survivor. Set `PARTICLE_BACK_TO_FRONT` for stable transparent ordering by camera depth. Only triangle indices change: birth order, vertex offsets and pick IDs stay fixed. The sort borrows the writable, readable index buffer as scratch. Set the camera handedness to match custom matrices. `particle_build_points` needs one vertex per survivor. For `standard_inst_vs`, `particle_pack_rgba32f_tex` writes four tight rows of RGBA32F (affine transform plus tint); upload the returned live width, not capacity. These builders reject short buffers without partial writes. See [the rendering tests](../tests/test_bifrost_ergo.sh).

For [compute updates](../tests/test_bifrost_gpu_particles.sh), import `std/bifrost/gpu_particles.asm` and emit `text`. Initialize a zeroed `GpuParticles` with a borrowed `particle_step_cs` compute pipeline and capacity. `upload` copies CPU slots. On a begun graphics command stream call `record_from_system` once per simulation tick. `CAP_INLINE_COMPUTE` (CPU, AMD and Metal) guarantees each step snapshots its own 32 bytes. Submit and wait before `live_count`, `sync`, another upload or `destroy`. By default, dead slots stay in place until `sync` compacts both arrays in birth order. The helper owns two mapped buffers, not the pipeline. The SIM driver models fills, not shader execution.

To compact the simulation on-device, record `record_pack(&gp, &cmd, &pack_pipe, &scratch)` after upload or a step. Supply a `particle_pack_cs` pipeline and disjoint GPU scratch of `pack_bytes(gp.count)` bytes (64 bytes of output and two 4-byte ranks per slot). Keep scratch live through completion. The scan and scatter preserve birth order, zero the tail and copy back to the original buffer, so the next step or expansion can consume it without a host round trip. `gp.count` remains the host upper bound until `sync`; use `live_count` only after waiting. Packing changes slot-based picks: use `BILLBOARD_PICK_ID` for stable identity. For rendering alone, prefer draw compaction below.

On `CAP_WORKGROUP_SHARED`, `record_pack_tiled(&gp, &cmd, &scan_pipe, &pack_pipe, &scratch)` uses `particle_scan_tile_cs` and the same pack shader and scratch. It scans 64 slots in 256 shared bytes, scans the tile totals in chunks, then scatters. This takes two dispatches for one tile and three for larger inputs (versus 14 global dispatches at 4,096 slots). The totals pass uses one workgroup, so dispatch counts alone do not predict throughput.

On `CAP_DEVICE_GRID | CAP_DISPATCH_INDIRECT`, use `record_indirect(&gp, &cmd, &step)` on `QUEUE_GFX` or `QUEUE_COMPUTE`. Both packing paths write the next grid during scatter, with no extra setup dispatch. Upload starts with the full slot range; deaths can leave holes, so only another pack or host sync shrinks the grid. Keep the stats buffer private. Use `record` for direct steps. Core's `DISPATCH_BIND_ONLY` snapshots four buffer addresses and up to 32 inline bytes without launching; follow it immediately with `dispatch_indirect` after synchronizing the grid producer with `BARRIER_TO_INDIRECT`. AMD resolves the grid address and front-end sync at submission. Compute keeps the cache flush and acquire but needs no graphics front-end stall. Wait for completion before replaying the same command on another queue or consuming its outputs there. Graphics passes still require `QUEUE_GFX`.

For GPU-resident billboards, `render_init` borrows a `particle_expand_billboards_cs` pipeline and allocates four vertices and six indices per slot. Call `record_expand` after simulation and before the render pass, then `record_draw` inside it. One direct indexed draw preserves slot order by default; dead slots produce degenerate triangles. For transparency set `GpuParticleExpandDesc.sort_pipe` to a borrowed `particle_sort_cs` pipeline. The in-place merge network moves dead quads to the end and orders live ones back-to-front, breaking ties by source slot. It needs no padding or scratch allocation, but costs `k*(k+1)/2` dispatches with barriers for `k = ceil(log2(slot_count))`. On devices advertising `CAP_WORKGROUP_SHARED`, optionally supply `tile_pipe` from `particle_tile_cs` alongside `sort_pipe`. It sorts 64-slot tiles in 256 bytes of shared memory and fuses the final six stages of each larger merge. For 159 slots this reduces 36 sort dispatches to six; CPU uses the global path. Leave both handles zero for opaque or additive particles. For sparse workloads on `CAP_DEVICE_DRAW_COUNT` devices, supply `compact_pipe` from `particle_compact_cs`. It compacts the **draw indices**, not simulation slots or vertices. Unsorted draws scan the expanded quads in place, preserving source order and pick IDs. Sorted draws need only one extra dispatch to find the first dead quad. The GPU writes a 20-byte indirect command after the indices; no extra buffer or host count readback is needed. Omit compaction when most slots are live. Use separate output buffers for overlapping views or frames, and `render_destroy` after completion.

### Optional Ergo modules

- [Canvas](../tests/test_bifrost_canvas.sh): import `std/bifrost/ergo_canvas.asm`, emit its `text` alongside `ui2d.text`. Supply a node array, add groups and primitives, and use setters to invalidate layout. `hit_test_detail` returns local coordinates. `emit_batches` appends in painter order to a begun batcher; discard the partial batch on failure.
- Sprite animation: initialize `canvas.SpriteClip` with `clip:init(&frames[0], count, looping)` and call `canvas.animate_sprite(&tree, node, &clip, elapsed)` before emission. `SpriteFrame` holds normalized UVs, an optional borrowed texture page and a strictly increasing exclusive `end_tick` (u64, in the caller's time units). `looping = 1` wraps; `0` holds the last frame. Seeking does not invalidate layout. Keep frames immutable and textures live through use. Nil pages use the batcher's current binding. Explicit pages use nearest/clamp and require `Ui2dConfig.tex_tbl_buf` with one `TEX_SLOT_STRIDE` per distinct page. **ABI:** Canvas nodes now occupy 168 bytes.
- [Render graph](../tests/test_bifrost_graph.sh): import `std/bifrost/ergo_graph.asm` and emit `text`. Declare resources, passes and uses, then call `Graph.compile` with caller-owned `Plan` arrays and `scratch_bytes` workspace. Mark required outputs and side effects. Allocate one resource per planned transient slot. Emit `recording` alongside Core and call `graph:record(cmd, visit, user)` on a begun command stream. It inserts barriers, calls `visit(cmd, pass, user)` in compiled order and stops on the first error. Discard failed command streams. Keep the graph, plan and their arrays alive and immutable until recording finishes. Recompile after edits. Recording does not allocate GPU memory, submit queues or provide cross-queue fences.
- Morphs: `morph_vertices(src, dst, vertices, targets, count)` applies weighted relative position and normal deltas before skinning. Each `MorphTarget` supplies dense data or an index per sparse delta. Exact in-place use is supported. Use separate output for repeated poses; discard output if a resulting normal is degenerate.
- [Terrain](../tests/test_bifrost_ergo.sh): `ergo.terrain_geometry` builds a +Y-facing mesh from a row-major `TerrainDesc.heights` grid. `spacing` is world distance per sample. Zero `segs_x`/`segs_z` preserves input resolution; other values resample bilinearly over the same extent. `local status, y = ergo.terrain_height(&desc, x, z)` samples the resulting triangles, not the source bilinear patch. Coordinates clamp to the mesh edges; a collapsed query interval returns `ERR_INVALID`.

### Temporal resolve

Pair `post_vs` with `temporal_fs`. Supply clamp-to-edge current color, previous resolved color and motion at slots 0, 1 and 2, respectively. Motion RG is previous UV minus current UV, including jitter. Set `TemporalUniforms` to reciprocal render dimensions and a history weight in [0,1]. Use zero on the first frame, camera cuts and resizes. The shader rejects off-screen history, clamps RGB to the current five-tap neighborhood and retains current alpha. Alternate separate history targets with `targets_flip` after successful resolution.

For [rigid motion](../tests/test_bifrost_motion.sh), import `std/bifrost/motion.asm`, emit `text`, and initialize a `History` with a `Slot` per node ID. Set jitter in pixels and use unjittered camera matrices. After world updates, call `node_uniforms` per opaque mesh and draw with `motion_vs` and `motion_fs` to a sampled floating-point color attachment (RGBA16F or RGBA32F, subject to `format_usage`). Capture with `history_capture` only after packing the frame. `history_reset` handles camera cuts; `history_resize` invalidates changed dimensions. Use `motion.attachment` to clear both motion channels to -2 and reject history outside geometry. New and recycled nodes emit the same sentinel. Reset history on LOD or topology changes. The pass is caller-scheduled. For skinned or morphed geometry, use `motion_deform_vs` with a 32-byte `DeformVertex` containing current and previous local positions and the same `node_uniforms`. For `motion_inst_vs`, use `instanced_uniforms` with the previous map width (zero if unavailable). Bind current and previous four-row RGBA32F world-transform maps at 0 and 1 with nearest filtering. The shader skips the previous map on invalid history. Preserve instance order and reset on remapping. Hidden nodes lose history at capture.

## Forward lighting

For linear HDR, pair `standard_vs` with `physical_fs`. The shader uses the stock draw uniforms for metallic/roughness GGX with correlated Smith visibility, Schlick Fresnel, a directional key, optional point light, ambient and emission. Tone map after lighting. For combined directional and environment lighting, pair `standard_vs` with `environment.environment_fs` from `std/bifrost/environment.asm`. Emit `environment.text`, use `config_default`, `fill_uniforms` and `bind_maps` with a 2:1 irradiance map and a vertical atlas of 2:1 prefiltered radiance slices, sharp to rough. Both maps require linearly filterable RGBA16F or RGBA32F. `fill_uniforms` preserves the directional key and emission. The shader adds split-sum environment lighting in the same pass instead of constant ambient. Set key intensity to zero for environment only, or set environment exposure to zero to skip map sampling.

For [clustered lighting](../tests/test_bifrost_clusters.sh), import `std/bifrost/clusters.asm`, emit `text`, and pair `standard_vs` with `clustered_fs`. Use `config_from_camera` for a perspective grid and a per-cell light budget. Supply one `Range` per cell and a flat u32 index array to `build`; on overflow it reports the total required without writing indices. Rebuild after camera or light changes. Use `pack_grid` (X by Y*Z) and `pack_indices` (width by 1) for nearest RGBA32F maps. Without atlases `bind_maps` writes a four-entry table with indices at 0, lights at 2 and grid at 3. Supply the same enabled lights as `scene_pack_lights_tex` below. Set `fill_uniforms` and `set_light_count` with actual texture widths and pass the 256-byte block via `mat_set_custom_fs_unif`. Slot 0 is unavailable for instance maps in this variant. For projected spotlight PCF, call `shadow_record` first, supply its R32F map in `Maps.shadow` (slot 1), then `set_shadow` after `fill_uniforms`. Only the packed casting spotlight is attenuated.

For clustered cascades, use the same camera for fitting and cluster configuration. Supply `Maps.cascades` (metadata, slot 4) and `Maps.atlas` (R32F, slot 5) and reserve six `TEX_SLOT_STRIDE` units. Record `shadow_record_atlas` before `set_shadow`. A spotlight can coexist on a separate `ShadowMap`: supply both maps and call `set_shadow` once after recording both. The shader reuses cluster view depth, searches inclusive far splits per contributing directional caster and clamps the four comparisons to the selected tile. The number of descriptors does not grow with the number of splits.

For independent directional shadows, fit one `ShadowCascadeOwner { slices, count }` per enabled casting directional light in light-table order. Counts and split ranges can differ. Use `shadow_atlas_grid(sum_of_counts)` for the tile grid and `shadow_cascade_owner_rows(owners, owner_count)` for the height of the 4-column RGBA32F metadata. Call `shadow_record_cascade_owners(map, owners, owner_count, metadata, renderer, scene, frame)` before packing lights. The leading owner rows contain the first absolute split row, count and near plane. Bind the same six slots as for a single atlas. Repack and re-record after editing owners; fence before reusing either texture. This layout requires clustered receivers; use `shadow_record_atlas` for standard forward materials.

For multiple casting spotlights, use `shadow_record_spots(map, metadata, renderer, scene, frame)` instead of `shadow_record`. Supply a mapped, single-level `5 x owner_count` RGBA32F texture (`MEM_GPU | MEM_UPLOAD`) and a square map divisible by `shadow_atlas_grid(owner_count)`. Bind `Maps.shadow` to the map's R32F texture and `Maps.spots` to the metadata (slot 6); reserve seven descriptors even without cascades. Each row stores four projector rows and tile origin/scale. Empty tiles have a zero W row, so they never sample stale depth. Metadata is scratch until recording succeeds; discard failed command streams. The packed light's last component is its one-based shadow row in enabled caster order, zero for noncasters. Repack lights and record the atlas together after edits. Fence before reusing metadata. Keep the atlas and metadata exclusive to that scene until its last receiver completes; handles identify allocations, not their contents. Use a separate atlas for directional cascades.

The small standard path uses one directional and one point light plus ambient. For `standard_multilight_fs`, pair it with a compatible `StandardLink` vertex shader. `scene_pack_lights_tex(&scene, dst, capacity)` returns `(status, width)`. Reserve `capacity * LIGHT_TEX_ROWS * 4` floats. On overflow the required width is returned without writing. Upload **width**, not capacity, by four RGBA32F rows, nearest sampling, no mips. Use `bind_forward_maps(&dev, &table, &maps)` with `ForwardMaps.lights` and optional `instances` and `shadow`. Provide **four** `TEX_SLOT_STRIDE` allocation units, even without cascades. Transforms occupy slot 0, depth slot 1, lights slot 2 and optional cascade metadata slot 3. Repack after changes; the light list must agree with the draw uniforms. At zero width there are no light samples.

For shadows, use `scene:bind_forward` with `ForwardMaps.shadow = &map.r32f_tex` and set `MAT_FLG_SHADOW_MAP` on the multi-light receiver. This checks the bound texture against the recorded spotlight; a manually supplied table remains caller-validated. Set `cast_shadow = 1` on one `SpotLightDesc` (`0 < outer_cos < 1`, positive range limits the far plane). Call `shadow_record` before recording color for the same scene. It selects the enabled spot and supplies its light VP and texel size automatically. Only that column receives the four-tap projected depth comparison; samples outside the projector stay lit. The forward shader samples either a spotlight or a directional atlas. Use the clustered shader to receive both together. Without a recorded owner directory, a second enabled directional caster returns `ERR_UNSUPPORTED` during packing; `shadow_record` rejects multiple enabled casting spots. Without a spot owner the existing directional path remains available. `shadow_update_spot` still sets an explicit camera for custom passes.

For directional cascades, call `shadow_fit_cascades(&camera, &desc, slices, count)` after updating the camera. Its inverse VP and depth range must agree. Supply `ShadowCascadeDesc.light_dir`, `lambda` (0 linear, 1 logarithmic with positive near), optional `max_distance`, `z_margin` for off-camera casters and `texel_size` (map width; zero disables snapping and reports zero `texel_world`). Discard the output on failure. For an atlas, set `texel_size` to the tile width, not the atlas width.

For automatic reception with `standard_multilight_fs`, set one directional light's `cast_shadow = 1` before packing lights. Use its direction for fitting. Initialize one square `ShadowMap` with side `shadow_atlas_grid(count) * tile_width` and a single-level `4 x count` RGBA32F texture with `MEM_GPU | MEM_UPLOAD`. Call `shadow_record_atlas(&map, slices, count, &metadata, &renderer, &scene, &frame)` before color. Set `ForwardMaps.shadow = &map.r32f_tex` and `ForwardMaps.cascades = &metadata`, then `scene:bind_forward(mesh, &dev, &table, &maps)` when setting up the mesh or changing resources. No material flag or custom shadow uniforms are needed. Keep the table and textures live and immutable until the frame fence completes. Rebind after changing the atlas or metadata handles.

The receiver binary-searches inclusive far splits using positive view depth, including orthographic and reverse-Z viewers. Outside the fitted range it stays lit. Four nearest comparisons clamp to the selected tile. Caster projections use forward depth. Each tile uses a separate pass with retained attachments: changing viewports mid-pass intermittently lost tiles on the Radeon 610M. Reserve uniforms for every visible caster in each pass. [Live regression](../tests/test_bifrost_ergo.sh) checks all three tiles, a clear fourth tile and shadowed versus lit receiver pixels.

For custom receivers using separate maps, apply each slice with `shadow_apply_cascade(&maps[i], &slices[i])`, then `shadow_record_cascades(maps, count, renderer, scene, frame)`. This updates world transforms once and ignores automatic spotlight selection.

For world-space instances use a pipeline or shader pair with `standard_inst_vs`, then `node_set_instance_map(&scene, mesh, table_va, width)`. Bind the four-row nearest RGBA32F transform/tint texture at slot 0. This sets the direct draw count to the texture width; `node_set_instance_count` may reduce it without changing sampling coordinates. Indirect arguments must stay within that width. Color and shadow vertices use the same affine rows and ignore parent transforms. Ordinary indirect draws do not require a transform map. `standard_inst_vs` exports the `StandardLink` prefix consumed by `standard_multilight_fs`; the latter uses material color rather than the trailing instance tint. Supply the same table VA for both passes.

Core `binding_view(&dev, &table, first, count, &view)` returns a borrowed, tightly packed descriptor range. Do not free the view. Use `write_tex_table` for a complete table; CPU draws read up to 16 descriptors from a written run and no longer need a trailing zero slot. For a shorter range of an existing run, pass `view.gpu_va` and the requested count in `Draw.binding_count` or `IndirectDraw.binding_count` (formerly reserved `flags`). Zero selects the encoded run. CPU clears previously bound slots outside that count. Native shaders must stay within the declared range; a buffer slice is not hardware isolation.

## Performance and profiling

Run `bash tests/bench_bifrost_ergo.sh /tmp/ergo.json` for the 22 Hydro hot loops (five warmups, 32 measurements, checksums, bounds and resource checks). UI flush here records SIM commands; it does not measure pixel throughput. `bash tests/bench_bifrost.sh /tmp/core.json` exercises native AMD queues, synchronization, memory placement, raw recording, scene updates, offscreen graphics and host shader lowering.

On Linux x86-64 with `perf` user-cycle access, AVX2 and live AMD, run `python3 tests/profile_bifrost.py --repeats 9 /tmp/bifrost-run` with a **new** output directory. Use `--suite bench_bifrost_ergo` for a CPU-only subset. The runner saves test logs, benchmark JSON and `profiles.json`. It records hardware counters once per native executable, then collects cycle samples and separate uninstrumented timings on repeated launches. Samples are attributed to the nearest preceding Sapphire map symbol, including test code and worker threads. Compare shares within a workload, not raw counts across workloads. The period varies by binary. Small fixtures are sensitive to sampling overhead. Compiler, shell and emulated target runs are excluded.

`tests/profile_bifrost.py --suite test_bifrost_ergo` reports median and nearest-rank p95 nanoseconds. `SPOTS_NS` times two independent spotlights on the same two receivers, with a box blocking only the red light. Both probes exclude atlas generation and readback. In 500 alternating launch pairs per GPU against `4aa6dfc1`, each launch checked receiver pixels, frame hash `93f31b4521db849d` and zero live resources. Median / p95 in microseconds:

| GPU | Original mixed pass | Updated mixed pass | Two spots |
|---|---:|---:|---:|
| Radeon 610M | 44.44 / 44.96 | 44.88 / 45.32 | 46.44 / 46.96 |
| RX 6700 XT | 97.78 / 111.48 | 99.54 / 112.16 | 94.38 / 102.92 |

The existing mixed pass cost 1.0% and 1.8% more at the median respectively. Two spots replace the directional cascades rather than adding to them. The unshadowed x86-64 fixture took 845M vs 851M median user cycles in 16 alternating CPU-pinned pairs of 100,000 four-lane calls.

Earlier baseline: `--suite test_bifrost_ergo` reports `CLUSTER_NS` separately from `GPU_NS`. It brackets the 256x256 two-receiver color pass with a one-cell list, one spotlight and three directional splits, excluding shadow generation and readback. Across 500 native launches per device, median / p95 were 44.48 / 45.00 us on the Radeon 610M and 81.76 / 120.72 us on the RX 6700 XT. These short, independently launched probes include GPU clock variability; they are not sustained frame times. Both devices passed receiver pixel checks and produced final frame hash `93f31b4521db849d` on every launch. On x86-64, 16 alternating pinned runs of 100,000 four-lane calls to the five-light unshadowed fixture in `tests/test_bifrost_clusters.sh` took 830M median user cycles before (`dfebe9aa`) and 823M after. Treat the difference as noise, not a speedup.

### Receiver latency versus sustained throughput

Run `bash tests/test_bifrost_ergo.sh` and repeat with `BIFROST_RECEIVER_REPLAYS=64`. Each replay waits for its fence before resubmitting the same graphics commands. GPU timestamps measure only the final submission, excluding host waits, shadow generation and validation copies. The first pass targets readback memory (`CLUSTER_NS`), then device-local color (`LOCAL_NS`), then also local texture descriptors and fragment constants (`RESIDENT_NS`). `BATCH_NS` is the per-pass mean of 32 more resident passes. The last pass returns to readback memory (`HOST_REPEAT_NS`); `MARK_NS` brackets no draws. The test compares both targets after the fence.

50 launches per condition per device, alternating replay order with 50 ms pauses, at `7d99a18f` plus the placement probe. Median / nearest-rank p95, microseconds:

| GPU, replays | Readback | Local color | Local color + inputs | Resident batch per pass | Readback again |
|---|---:|---:|---:|---:|---:|
| 610M, 0 | 44.80 / 45.08 | 44.40 / 44.80 | 44.40 / 44.68 | 44.08 / 44.19 | 44.04 / 44.60 |
| 610M, 64 | 44.00 / 44.44 | 44.22 / 44.64 | 44.16 / 44.44 | 44.07 / 44.27 | 44.00 / 44.32 |
| 6700 XT, 0 | 118.60 / 122.20 | 89.08 / 89.28 | 92.20 / 92.72 | 85.57 / 86.37 | 101.16 / 101.40 |
| 6700 XT, 64 | 36.04 / 36.24 | 24.20 / 24.40 | 21.72 / 21.84 | 20.97 / 21.01 | 35.16 / 35.28 |

The discrete GPU wins under sustained load. In four separate 256-replay runs, Linux hwmon `sclk` rose from 0-80 MHz at launch to 545-670 MHz after 18-19 ms and about 2.62 GHz after 100 ms. These are sampled clocks, not per-draw counters. The first launch alone misses that ramp. Even warm, writing the discrete GPU's color target in host memory costs substantially more than local rendering; the integrated GPU shares system memory. Back-to-back timestamps took 0.48 us warm on the discrete GPU and 0.24 us on the integrated GPU. These are fixed-order probes, not independent estimates of every cache or transfer cost.

On the integrated changes, 50 more launches per device and replay setting gave these median / p95 times in us. The directional probe uses two owners with two splits and one split respectively. Only the mixed command is replayed; the directional probe runs once afterwards. Every run checked distinct red and green visibility, final hash `93f31b4521db849d` and zero live resources.

| GPU, replays | Mixed readback | Resident batch per pass | Two directional owners |
|---|---:|---:|---:|
| 610M, 0 | 44.20 / 44.56 | 43.50 / 43.62 | 41.20 / 41.56 |
| 610M, 64 | 43.36 / 43.92 | 43.48 / 43.59 | 41.20 / 41.48 |
| 6700 XT, 0 | 115.94 / 117.68 | 85.64 / 86.28 | 107.02 / 107.48 |
| 6700 XT, 64 | 36.04 / 36.20 | 20.65 / 20.73 | 37.24 / 37.48 |

### Retained rendering and skinning

On native x86-64, `cluster_assign` (16 x 9 x 8 cells, 64 bounded lights) fell from about 908 us to 78 us p50 by transforming each light once per traversal and intersecting shared angular planes instead of testing every light in every cell. Both produced 2,176 assignments with index checksum `0x398acfee54ee8393`. This excludes texture upload and shading.

Seven alternating native x86-64 launches against `af29bee6` with the same extended harness gave these median p50 times. All 20 checksums matched. These are CPU workloads, not frame times.

| Workload | Before (us) | After (us) |
| --- | ---: | ---: |
| All hits, 1,024 overlapping Canvas rectangles | 264.68 | 11.64 |
| Compile 1,024 passes, reverse transient order and shared readers | 700.57 | 144.08 |
| Skin 2,048 vertices, 32 consecutive identical influence records per run | 160.41 | 61.13 |
| Same skinning with bounds | 165.01 | 65.18 |
| Skin 2,048 vertices, different weights on every vertex | 160.74 | 161.22 |

Canvas walks the resolved tree backwards, stopping when the requested stack is full. Graph compilation reuses dead scratch for stable transient ordering and remembers the second writer for early readers. Best-fit slot selection still scans allocated slots. Skinning shares the matrix and normal cofactors only within exact runs; varying weights show no clear benefit. No vertex reordering or persistent cache is required.

### Draw and asset fast paths

The single-target pick replay reuses the opaque color pass's uniform bindings, including custom bindings. It needs no second set of 256-byte draw slots. Sort scratch is temporary: after ordering, opaque keys can hold replay addresses. Static batches pack tint once per mesh and rebase u32 indices four at a time with a scalar tail. Billboards pack color and pick ID once per particle.

MEX reads position and attribute records directly from the prepared streams. TEX decodes native mips directly into matching linear mappings, retaining CRC and codec checks. Budget codec workspace even on this path. Padded or tiled destinations and block conversion still need staging; compressed SPK entries also need space for the unpacked TEX.

On the reference machine, seven alternating launches per revision (`033ca78d` vs `ac43410b`) gave these medians. All 17 Ergo checksums matched. The recording measurements overlap; the small difference isn't evidence of a frame-rate improvement.

| Workload | Before | After |
| --- | ---: | ---: |
| Static merge, 19,200 vertices | 842 us | 660 us |
| 4,096 billboards | 441 us | 385 us |
| 4,096 points | 248 us | 217 us |
| 720p CPU record + submit, 1,000 draws | 158 us | 155 us |

In five `bench_bifrost` profiles per revision, heap sifting fell from 13.1% to 9.8% of host samples. Corphish AquaJet decode with the 8- and 16-byte BCn transforms rose from 5,392 to 5,772 MiB/s and 6,441 to 6,909 MiB/s respectively. This isolates a highly compressible synthetic workload, not texture upload throughput: `tools/bench_corphish.py`'s `bench_corphish_one` with `bytes(range(256))*4096`, arguments `2, 1, 1, 17, facade, 0, 1, 100`, facade 9 or 10, median of nine runs.

### Reference measurements

Ryzen 9 7950X, RX 6700 XT and Radeon 610M, Linux, renderer `1e87003e`, profiling harness `9805074c`. These are workload-specific observations, not CI thresholds or display frame rates. 26 native executables, nine profiles each, 352,931 user-cycle samples. No timing claims for other silicon.

| Workload | RX 6700 XT | Radeon 610M |
| --- | ---: | ---: |
| 720p PBR, 1,000 draws + 1,000 culled, synchronous wall mean | 340 us | 748 us |
| 720p headless mailbox, three in flight, wall mean | 313 us | 536 us |
| 1080p offscreen, three in flight, wall mean | 276 us | 1,002 us |
| 1080p compute, local memory, GPU mean | 33.4 us | 226.2 us |
| Same compute writing host-visible memory, GPU mean | 320.3 us | 224.7 us |
| 256x256 Ergo multipass, GPU median | 345.2 us | 145.7 us |

The last row is a single instrumented frame per launch, not sustained throughput. It includes culling, two 128x128 shadow passes **and readbacks**, HDR, post and UI. Median stage times in that order were 119.8 / 91.2 / 97.0 / 39.7 us on the discrete GPU and 28.2 / 24.1 / 88.8 / 4.5 us on the integrated GPU. Stage medians need not sum to the frame median. The smaller test includes synchronization and transfer costs; it does not isolate shader speed or explain the difference by itself.

- **Submission:** raw recording cost 22.2 ns/draw. The synchronous 720p scene spent 158.3 us recording and submitting; wall p50/p95 was 337/354 us. In the combined Core benchmark, `record_scene`, `pack_draw_ubo` and `heap_sift_down` accounted for 22.4%, 18.3% and 12.7% of host samples. Profile uniform reuse and ordering before tuning packet emission.
- **CPU rendering:** native AVX2 720p demo took 1.99 ms/frame (median ten-frame total divided by ten). The whole executable also runs small IR parity scenes: its 38.9% standard fragment shader, 30.1% interpreter and 18.9% tile-task shares are not an AOT-only breakdown.
- **Ergo:** p50/p95 in us: 1,344 mixed UI quads 36/51; 2,048 atlas sprites 128/166; 840 visible tiles 34/34; 4,096 particle updates 69/72; billboards 435/440; 2,048 skinned vertices 166/170; 19,200-vertex static merge 844/856. Vertex writing and static batching together took 24.8% of hot-loop samples. Reuse static merges rather than rebuilding each frame.
- **Assets and sampling:** BC7 subset fitting and sRGB conversion stand out during texture preparation. The AVX2 mip fixture spent 32.6% of samples in texel fetch and 2D sampling together. Preprocessed assets avoid repeated encoding work. Intel, NVIDIA and Adreno lowering times measure CPU code generation only.

## Driver contracts

Sample a mip range without copying the texture by setting `TexBinding.first_mip` and `mip_count` before `write_tex_table`. Count zero means through the last allocated mip. **ABI change:** `TexBinding` grew from 16 to 24 bytes. Zero both new fields for whole textures. Invalid ranges return `ERR_INVALID`; partial ranges require `CAP_MIP_VIEWS` (CPU and AMD), otherwise `ERR_UNSUPPORTED`. This does not enable render-to-mip. [Live sampling test](../tests/test_bifrost_mip_live.sh) checks both LOD clamps.

The [machine-readable driver matrix](bifrost-capabilities.json) tracks selected Core operations, Hydro/Ergo integration and the kind of evidence available per driver. Its flags are checked against `drivers/features.asm`; they describe driver implementation, not unexposed silicon features or a claim of live verification for every operation.

For compute-written textures, check `USAGE_STORAGE` and call `storage_view(&caps, &texture, &buffer)` with caps from the owning device. CPU and AMD expose single-level linear, non-depth formats with whole 32-bit words per texel. Bind `buffer.gpu_va` to a Hydro compute buffer slot and use `texture.pitch / 4` for the row stride in words. Data is raw (no automatic normalization or sRGB conversion). Insert a compute-to-graphics barrier before sampling; never free the borrowed buffer separately. For typed linear access, `storage_image(&caps, &texture, expected_format, &image)` checks the exact format, pitch and Hydro's 32-bit byte-offset range. Bind `image.gpu_va` as `[u32]` (R32U), `[f32]` (R32F) or `[f32x4]` (RGBA32F). Guard coordinates against `image.width` and `image.height`, then index `pixels[y * image.stride + x]` in texels. This uses ordinary compute loads/stores, not native tiled image instructions. The live AMD test checks every pixel of a pitched 248 x 256 R32U image.

For a GPU-produced linear buffer, `USAGE_MIP_WRITE` enables `std/bifrost/transfers.asm` on multi-level textures. Emit `transfers.text`, `transfers.shaders` and `table: emit transfers.programs` for the AMD target. Relocate the table with `bf.bind_programs` (two programs, words then vectors); create the needed compute pipelines in `transfers.Pipelines` (4 and 16 bytes per texel respectively). Call `transfers.record(&cmd, &pipelines, &source, pitch_bytes, &texture, level)` once per level. Source rows must contain whole texels in the destination format. The source, destination level and command storage must not overlap. Barrier after a compute producer, batch independent writes, then use `BARRIER_COMPUTE | BARRIER_TO_GFX` before sampling. Keep resources live until the fence. This writes AMD SW_4KB_S tiles and packed tails with buffer stores, without a host round trip or extra staging allocation. It does not make the texture a linear `storage_image`.

For native stores on `amd_rdna2` or `amd_rdna3`, emit `transfers.image_shader` and `transfers.image_program`, then relocate **two** programs (words, vectors) with `bind_programs`. Supply the desired handles in `Pipelines.image_words` and/or `image_vectors`; leave unused fields zero for buffer fallback. Set `Pipelines.descriptors` to a mutable cursor over a separate 16-byte-aligned, CPU-mapped GPU upload buffer. Each successful native `record` consumes one 48-byte table entry. Keep its bytes immutable until the fence; reset the cursor from the original slice only after completion. UINT views preserve every bit of 4- and 16-byte texels, including floating-point payloads. Incompatible native compute tags return `ERR_UNSUPPORTED`; bundles can fall back to portable IR.

For arbitrary compute writes, declare `texture output_map: texture2d @ 0` in Hydro and call `image_store(output_map, x, y, value)` with `u32` coordinates. Match `u32`/`f32` or `u32x4`/`f32x4` values to the bound single-channel or RGBA format. The view determines numeric conversion. Guard the extent and avoid competing writes. Use `write_tex_table` with a single-level `TexBinding` at the reflected slot, set `Dispatch.buf_va[3]` to the table GPU address (leaving buffers 0..2), and barrier before reading. This uses fixed-table ShaderIR, not bindless IR2. Only RDNA2/3 lower this operation; other native targets reject it.

`BIFROST_MIP_RUNS=50 bash tests/test_bifrost_mip_live.sh` compares every byte of the 67x39 padded-source chains against the CPU uploader. Repeat with `BIFROST_IMAGE_FIRST=1` to reverse the order. Median / p95 GPU microseconds for the seven dispatches, excluding host setup and readback:

| Device | Order | Scalar buffer | Scalar image | Vector buffer | Vector image |
|---|---|---:|---:|---:|---:|
| Radeon 610M | Buffer first | 8.36 / 8.80 | 23.56 / 24.93 | 33.70 / 37.84 | 26.98 / 29.04 |
| Radeon 610M | Image first | 25.20 / 27.76 | 7.84 / 9.08 | 33.66 / 37.76 | 26.86 / 29.12 |
| RX 6700 XT | Buffer first | 35.20 / 35.96 | 37.98 / 38.76 | 39.70 / 40.52 | 37.16 / 38.64 |
| RX 6700 XT | Image first | 38.48 / 39.28 | 34.62 / 35.72 | 40.34 / 41.52 | 37.28 / 38.68 |

Scalar results depend on order; native vector writes won in both orders. These are short dispatches, not sustained bandwidth. Both devices are GFX10.3. For GFX11, `llvm-mc` disassembly through `s_endpgm` and `llvm-mca -mtriple=amdgcn -mcpu=gfx1100 -iterations=100` give 25 vs 56 scalar and 31 vs 63 vector instructions per straight-line pass (image vs buffer). This is an offline issue model, not hardware timing. Use `BIFROST_AMD_TARGET=amd_rdna3` only on matching devices.

Use `format_usage` for each required operation, not just the compression family. Check `CAP_INDEXED` before indexed geometry, `CAP_DRAW_INDIRECT` for lists and `CAP_DISPATCH_INDIRECT` for compute grids. Only `CAP_DEVICE_DRAW_COUNT` permits a preceding GPU pass to generate the count and records in the same stream. Use the compute-to-indirect barrier. Host replay requires readable, synchronized arguments. CPU indirect arguments and counts must be in live mapped slabs.

| Driver | Indexed | Indirect draw | Indirect dispatch | Evidence |
| --- | --- | --- | --- | --- |
| CPU | Yes | Host | Host | x86-64 and AArch64 execution, AOT/IR comparison |
| SIM | Modeled | Modeled | Modeled | State and hazard checks, not pixel rendering |
| AMD | Yes | Device count | Yes | Live RDNA2 compute and graphics |
| Adreno | Yes | Host replay | No | Cross-build; live tests require the target device |
| Intel | Yes | No | No | Offline index-range and fill packets |
| NVIDIA | No | No | No | Offline fill packets; array draws only |
| Metal | Direct U16/U32 | Host replay, unindexed and zero-based | No | Both Darwin ABIs with mock Objective-C, not live Metal |

Metal resolves each nonzero compute address to a live slab and passes the byte offset to the encoder. Out-of-slab addresses fail submission. `Dispatch.unif_va` binds a borrowed uniform slice unless inline push bytes take precedence. Metal records push data inline and synchronously replays each dispatch before reusing the constant buffer. Oversized packets fail instead of truncating. Metal indexed draws support `first_index`, signed `vertex_offset` and instancing, with zero `first_vertex` and `first_instance`. The driver checks slab bounds; the caller must keep index spans and referenced vertices within their own buffer slices.

Intel and NVIDIA `COPY_FILL_U32` encode one device write per word and need sufficient command storage. NVIDIA's release packet addresses 40 bits. These paths do not require a CPU mapping of the destination. A successful static link alone does not establish live feature support.
