# Bifrost rendering capabilities

Use [Ergo](../std/bifrost/ergo.asm) for rendering, [Core](../std/bifrost/bifrost.asm) for explicit work, and [static](../std/bifrost/static.asm) for a fixed target. Drivers own native encoding. A shader target, a hardware feature and an operation usable through a driver are three different things. The [draw2d operation migration](draw2d-to-bifrost-migration.md) maps legacy symbols, layouts and parity boundaries to this API.

## Engine coverage

The middle column names usable Bifrost paths, including opt-in modules. The last column lists missing integration or capabilities to check before depending on them; it is not a claim about what the silicon can do.

| Area | Available in Bifrost | Not automatic or not covered |
| --- | --- | --- |
| 2D composition | Ordered quad batches, atlas regions, viewport-culled tilemaps, tint, flip, scale, pivot rotation, scissors, three/nine-slice, overlay passes | Retained canvas tree, tilemap streaming, arbitrary masks |
| Vector drawing | Gradients, borders, rounded rectangles, shadows, discs, joined polylines, quadratic and cubic Bezier strokes | General path fills, dash patterns, antialiased stroke joins |
| Text | R8, SDF and MSDF glyph quads | Shaping, layout, fallback and atlas management remain upstream |
| Scene and cameras | Hierarchy, transforms, layers, perspective, orthographic, reverse Z, orbit, projection and rays | Stereo/multiview, camera rigs and camera-relative large worlds |
| Geometry | Procedural meshes, submeshes, [integer vertex indices for auxiliary streams](hydro-shaders.md#effective-vertex-index), static merging, dynamic streams, instancing, indirect lists and distance detail levels | Automatic merging of arbitrary materials, meshlets, streaming terrain |
| Visibility | Sphere/frustum tests, opaque blocker volumes, sorted transparency, CPU/compute frustum compaction | Depth-pyramid occlusion, hardware visibility queries, spatial acceleration and LOD hysteresis |
| Interaction | Object IDs, MRT or separate picking, ray/sphere and ray/box tests | Triangle acceleration structures, asynchronous pick queues |
| Materials | Basic, standard, textured variants, alpha cutout, per-stage uniforms, custom Hydro pairs, cached pipelines | Material graph compiler, reflection-driven binding and hot reload |
| Lighting | Ambient, directional, point, spotlight cones, opt-in forward light texture, directional and projected spotlight PCF, instance-map casters | Clustered lighting, point shadows, multiple simultaneous shadow maps, cascades, area lights, probes and image-based lighting |
| Motion | Clips, mixer, quaternion transforms, CPU skinning, packed joint matrices, deterministic CPU particles with billboard, point and instance outputs | Automatic GPU skinning selection, morph tracks, GPU particle simulation |
| Assets | OBJ, GLB, MEX, packed texture adapters, mip generation/upload, texture cache | Background streaming, virtual textures, full glTF extension coverage |
| Frame effects | Offscreen targets, fog, sky, HDR, bloom, blur, tone mapping, FXAA, four-tap resolve, lens shader, custom passes | Render graph scheduling, native multisample attachments, temporal AA, motion vectors, SSAO and reflections |
| Shader stages | Hydro vertex, fragment and compute; varyings, MRT, 2D/3D texture sampling, derivatives, workgroups, barriers, atomics, portable IR and native lowering | Not every instruction is available on every target. No general Core storage-image, tessellation, mesh or ray pipeline contract |
| Execution | Buffers, textures, slabs, commands, copies, fills, barriers, queues, fences, timestamps, swapchains | Backend-specific restrictions on copying, formats, synchronization and presentation; no universal sparse residency contract |
| Diagnostics | Debug lines/points, GPU profiler, frame hashes, SIM, VAPOR, Defogger and packet tests | Per-device silicon coverage is separate from cross-compilation |

## Hydro application paths

Start with [the scene demo](../examples/gpu/bifrost_three_demo.hydro). `RendererSetup` borrows the supplied window, storage and programs. Keep it at a stable address through `:close()`. The host emits `ergo_setup.runtime`. Offscreen rendering needs no window or presenter.

`window_present.sync_window` tracks backing pixels, including Retina scale-only moves. `chrome_h` is also in backing pixels. Resync after pumping the window and before acquiring a new frame; do not multiply Linux or Win32 client dimensions by the [display scale](window-vm-hydro.md#display-scale) again.

### Authoring a material

Declare `export shader vertex` and `export shader fragment` with a shared varying type. See [basic_vs/basic_fs](../std/bifrost/shaders.hydro) for the minimal pair and [the shader specification](portable-gpu-shaders.md) for target metadata. Compile the Hydro module with `./hydro compile --reproducible my.hydro -o my.asm`. Emitting a stage is explicit; importing the module alone emits no code.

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
- `ui_bezier(&batch, &stroke, scratch, samples)` takes three or four `UiPolyline` control points. Provide `samples` writable `UiPoint`s (at least two, including endpoints). The sampled stroke uses the same joins and capacity rules as a polyline.

### Particles

Emit `ergo.anim`. Initialize a `ParticleSystem` with `particle_system_init(&system, storage, capacity, seed)`. Spawn individual particles or use a `ParticleEmitter` for bursts or continuous emission. Burst and rate calls return `(status, spawned)`; `ERR_OOM` means only the available slots were filled. Rate emission retains fractional credit, not a backlog. `particle_system_step` applies gravity and drag and compacts survivors in birth order.

`particle_build_billboards` needs four vertices and six indices per survivor. Set the camera handedness to match custom matrices. `particle_build_points` needs one vertex per survivor. For `standard_inst_vs`, `particle_pack_rgba32f_tex` writes four tight rows of RGBA32F (affine transform plus tint); upload the returned live width, not capacity. These builders reject short buffers without partial writes. See [the rendering tests](../tests/test_bifrost_ergo.sh).

### Forward lighting

The small standard path uses one directional and one point light plus ambient. For `standard_multilight_fs`, pair it with a compatible `StandardLink` vertex shader. `scene_pack_lights_tex(&scene, dst, capacity)` returns `(status, width)`. Reserve `capacity * LIGHT_TEX_ROWS * 4` floats. On overflow the required width is returned without writing. Upload **width**, not capacity, by four RGBA32F rows, nearest sampling, no mips, slot 0. Repack after changes; the light list must agree with the draw uniforms. At zero width there are no light samples.

For shadows, bind `map.r32f_tex` nearest/clamp at slot 1 and set `MAT_FLG_SHADOW_MAP` on the multi-light receiver. Set `cast_shadow = 1` on one `SpotLightDesc` (`0 < outer_cos < 1`, positive range limits the far plane). Call `shadow_record` before recording color for the same scene. It selects the enabled spot and supplies its light VP and texel size automatically. Only that column receives the four-tap projected depth comparison; samples outside the projector stay lit. A second shadow owner returns `ERR_UNSUPPORTED`. Without a spot owner the existing directional path remains available. `shadow_update_spot` still sets an explicit camera for custom passes.

For world-space instances use a pipeline or shader pair with `standard_inst_vs`, then `node_set_instance_map(&scene, mesh, table_va, width)`. Bind the four-row nearest RGBA32F transform/tint texture at slot 0. This sets the direct draw count to the texture width; `node_set_instance_count` may reduce it without changing sampling coordinates. Indirect arguments must stay within that width. Color and shadow vertices use the same affine rows and ignore parent transforms. Ordinary indirect draws do not require a transform map. Instance transforms and multi-light data both use slot 0; combining them requires custom bindings.

## Performance and profiling

Run `bash tests/bench_bifrost_ergo.sh /tmp/ergo.json` for the 17 Hydro hot loops (five warmups, 32 measurements, checksums, bounds and resource checks). UI flush here records SIM commands; it does not measure pixel throughput. `bash tests/bench_bifrost.sh /tmp/core.json` exercises native AMD queues, synchronization, memory placement, raw recording, scene updates, offscreen graphics and host shader lowering.

On Linux x86-64 with `perf` user-cycle access, AVX2 and live AMD, run `python3 tests/profile_bifrost.py --repeats 9 /tmp/bifrost-run` with a **new** output directory. Use `--suite bench_bifrost_ergo` for a CPU-only subset. The runner saves test logs, benchmark JSON and `profiles.json`. It records hardware counters once per native executable, then collects cycle samples and separate uninstrumented timings on repeated launches. Samples are attributed to the nearest preceding Sapphire map symbol, including test code and worker threads. Compare shares within a workload, not raw counts across workloads. The period varies by binary. Small fixtures are sensitive to sampling overhead. Compiler, shell and emulated target runs are excluded.

### Draw and asset fast paths

The single-target pick replay reuses the opaque color pass's uniform bindings, including custom bindings. It needs no second set of 256-byte draw slots. Sort scratch is temporary: after ordering, opaque keys can hold replay addresses. Static batches pack tint once per mesh and rebase u32 indices four at a time with a scalar tail. Billboards pack color and pick ID once per particle.

MEX reads position and attribute records directly from the prepared streams. TEX decodes native mips directly into matching linear mappings, retaining CRC and codec checks.

**TEX1 upload scratch.** Before allocating, call `ergo.tex_scratch_query(&upload, &need)` with a `TexUploadDesc` containing the open device, validated TEX1 bytes (`tex_buf`, `tex_len`) and `mip_level` (an index, `TEX_MIP_TAIL` or `TEX_MIP_ALL`). No scratch or texture output is needed. On `OK`, `TexScratch` gives `bytes: u64` and `align: u64` (64 bytes). Zero bytes permits nil scratch. Planning reads the header, selected mip descriptors and relevant Corphish frame headers, not the decoded image. It does not allocate, upload or replace payload integrity checks.

The peak is the largest selected level, not their sum. Each level retains aligned raw staging for padded/tiled uploads or block expansion; matching native layouts need none. Codec work (zero for raw/LZ4, fixed for Zstd, frame-dependent for Corphish) and RGBA expansion reuse the same space after staging. `ERR_INVALID`, `ERR_UNSUPPORTED` and `ERR_OVERFLOW` distinguish malformed input, unsupported layouts/formats and unrepresentable sizes. Short scratch returns `ERR_OOM` before texture allocation and leaves both outputs untouched. With sufficient scratch, device allocation can still fail independently.

**Pack staging.** Resolve a `PackLoc` by path or hash. `ergo.pack_tex_scratch_query(&pack, &loc, nil, &stage)` budgets the read only. Raw entries use a borrowed slice and zero read space. For compressed entries, use `pack_slice_or_read` with `align_up(loc.logical_bytes, 64)` bytes at the front of `stage.bytes` for the unpacked TEX1 and the remainder as read workspace. Once the inner bytes are available, run `tex_scratch_query` on them, then `pack_tex_scratch_query(&pack, &loc, &inner, &total)` for `pack_load_tex`. The result retains the aligned prefix plus the larger of read and upload workspace. To avoid reading twice, keep the staged bytes and call `tex_load_memory` with the remaining space instead.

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

### Adreno DXG readback

On ARM64 WSL2, request `MEM_READBACK` on the backing slab, then wait for the GPU fence and call `sync_host` before reading. Command, shader and export slabs retain the default mapping. `CAP_HOST_WC` still applies: the cache preference can be ignored, and a rejected allocation is retried without it. Keep `copy_wc_to_wb` for repeated reads from WC mappings.

On Snapdragon X Elite X1E80100, Adreno X1-85 driver 31.0.148.0, equal-sized D3D12 custom L0 buffer heaps with `WRITE_COMBINE` versus `WRITE_BACK` differed only at offset 60 in the 304-byte allocation descriptor (`0x40000c` versus `0x40008c`). Sapphire sets only bit 7 there, not the reserved WDDM `CreateCached` flag. This is driver-specific evidence, not a portable ABI.

Run `TMPDIR=/tmp bash tests/test_bifrost_adreno_live.sh` on that hardware. Each pass checks all 65,536 GPU-written pixels, sequentially or with stride 40,503 modulo 65,536. Median ns per 256 KiB pass (nine runs pinned to CPU 0, 16 passes per order, WSL2 6.18.64.2):

| Mapping | Sequential | Scattered |
| --- | ---: | ---: |
| Dedicated readback | 154,638 | 158,702 |
| Mixed command/upload/readback | 3,398,863 | 370,009 |
| Staged RAM, excluding copy | 80,904 | 81,849 |

## Driver contracts

With `CAP_RASTER_MODES` (AMD GFX10.3), `GfxDesc.topology` accepts `Topology.LINE_STRIP` and `Topology.TRI_FAN` in addition to the original four primitives. OR `GFX_WIREFRAME` into triangle lists, strips or fans to draw their edges, or `GFX_DEPTH_CLAMP` into any topology to clamp depth to [0, 1] instead of clipping at the near and far planes. These bits belong in `topology`, not `flags`. Both default off. For line lists, strips and wireframes, OR `width_eighths << GFX_LINE_WIDTH_SHIFT` into `topology` (16-bit unsigned, zero defaults to one pixel). For example, `24 << GFX_LINE_WIDTH_SHIFT` requests three pixels. Other built-in drivers reject the extended modes. Ergo materials using these modes need a pipeline cache or an explicit pipeline.

AMD linear, single-mip color targets support RGBA8, BGRA8, R8 UNORM, RGBA8 sRGB/SNORM, RGB10A2 UNORM, R11G11B10F, RG16F, RGBA16F, RGBA32F, R32F and R32U. Match the pipeline's ordered formats to the pass. Use `mrt 0, rgba32f` for RGBA32F and R32F, a single integer export for R32U, and packed half exports otherwise. The hardware writes only the target channels. Color clears run even without a draw; supply linear floats for sRGB (alpha stays linear) and signed floats for SNORM. Each of the four slots can blend independently except on R32U.

`FMT_RGB10A2` and `FMT_R11G11B10F` are four bytes per texel, red in the low bits. RGB10A2 stores normalized RGB and two bits of alpha. R11G11B10F stores unsigned floats and samples with alpha 1. Its clears clamp negatives to zero, round to nearest even, saturate finite overflow, preserve positive infinity and canonicalize NaNs. Both support filtered sampling and mip chains on AMD; query `format_usage` before allocation on other backends.

AMD samples pre-encoded BC1 through BC7, including `FMT_BC2`, `FMT_BC2_SRGB`, `FMT_BC4_SNORM`, `FMT_BC5_SNORM` and `FMT_BC6H_SF16`. These are sampled textures, not attachments. `TexBinding.wrap` and Ergo `Texture2D.wrap` support independent U/V repeat, clamp-to-edge, mirrored repeat and clamp-to-border on AMD and CPU. Other built-in backends reject independent axes, mirror and border rather than substituting repeat or clamp. TEX1 border defaults to transparent black (zero RGBA); explicit Bifrost bindings can select opaque black or opaque white. `TextureDesc.depth` 0 and 1 both mean 2D; only CPU accepts volumes. CPU supports independent addressing and border colors, but not `CAP_SAMPLER_STATE`'s LOD-range, bias or compare controls.

With `CAP_SAMPLER_STATE` (AMD GFX10.3), `TexBinding` and `TexCreateBindDesc` accept independent U/V modes, border colors and fractional mip controls without a larger descriptor. Set the sampler on each binding; texture allocation does not override later bindings. Ergo `Texture2D` takes the same `wrap` word and the bias in `min_filter`.

- `wrap`: use the existing mode for U. V inherits U unless you OR in `(v_mode + 1) << WRAP_V_SHIFT` (`ergo.wrap_uv(u, v)` packs it). `ergo.tex_wrap(&header)` translates TEX1 U/V by meaning; `ergo.texture2d_from_header(tex, &header, &view)` initializes a view from that header. `tex_load_memory` and `pack_load_tex` default to the TEX1 header; `tex_load_memory_override` and `pack_load_tex_override` take an optional sampler pointer, including explicit repeat (0), without changing legacy descriptor layouts. `pack_tex_cache_acquire` stores the canonical header and neutral texture data: create separate `Texture2D` views for shared residency and bind each view independently. `texture2d_init` retains the legacy repeat default; assigning a single mode to `Texture2D.wrap` still applies to both axes. For an opaque border add `BORDER_OPAQUE_BLACK << WRAP_BORDER_SHIFT` or `BORDER_OPAQUE_WHITE << WRAP_BORDER_SHIFT` (AMD/CPU).
- For a mip range, OR `WRAP_LOD_RANGE | (min_q8 << WRAP_MIN_LOD_SHIFT) | (max_q8 << WRAP_MAX_LOD_SHIFT)` into `wrap`. Use 0..4095 in units of 1/256 level, minimum first. Both limits clamp to the last available mip. `WRAP_LOD_RANGE` alone selects level zero; omit the entire field to use the full chain.
- `filter`: choose a mip filter and OR in `(bias_q8 & 0x3fff) << FILTER_LOD_BIAS_SHIFT`, with signed bias -8192..8191 in the same units. For example, `0x3f80 << FILTER_LOD_BIAS_SHIFT` biases by -0.5 level.

Classic `amd_rdna2` [shader tuples](portable-gpu-shaders.md) can use `gather2d`, `gather2d_lz` and `sample2d_lz` with the same texture table as `sample2d`. These are shader operations, not sampler flags; a single binding can serve both implicit and zero-LOD calls.

For `sample2d_c`, `gather2d_c` and their `_lz` variants, OR one of `FILTER_COMPARE_{NEVER,LESS,EQUAL,LEQUAL,GREATER,NOT_EQUAL,GEQUAL,ALWAYS}` into `TexBinding.filter` on `CAP_SAMPLER_STATE` devices. These are pre-shifted flags, **not** the depth-test `Compare` enum. NEVER is zero, indistinguishable from an ordinary default binding. Nonzero functions require the capability; the comparison shader operations themselves require classic `amd_rdna2` even for NEVER. Ordinary samples ignore this field. For example, `FILTER_LINEAR | FILTER_COMPARE_LEQUAL` filters the results of `reference <= texel.r`, not the texels themselves. The comparison instruction does not change which formats can be bound.

`write_tex_table` checks sampler encodings for the whole call before writing. This is not a transaction for texture errors or across separate calls (including Ergo's 16-slot batches).

Check `CAP_INDEPENDENT_BLEND` for independent AMD blend presets. `GfxDesc.blend` selects MRT0 as before. For MRT1–3, OR `BLEND_OPAQUE`, `BLEND_ALPHA`, `BLEND_PREMUL` or `BLEND_ADDITIVE` into `GfxDesc.flags` at `GFX_BLEND1_SHIFT`, `GFX_BLEND2_SHIFT` or `GFX_BLEND3_SHIFT`. For example, `BLEND_ALPHA << GFX_BLEND2_SHIFT` blends only MRT2 when the other fields are zero. Secondary targets default to opaque. AMD rejects invalid presets and nonzero presets on absent targets with `ERR_INVALID`, and R32U blending with `ERR_UNSUPPORTED`. Other drivers return `ERR_UNSUPPORTED` for nonzero secondary presets.

With `CAP_BLEND_EQUATIONS`, set bit `GFX_EQUATION_SHIFT + i` in `GfxDesc.flags` to interpret slot i's preset as `GFX_EQUATION_MIN`, `GFX_EQUATION_MAX`, `GFX_EQUATION_SUBTRACT` (source minus destination) or `GFX_EQUATION_REVERSE_SUBTRACT` (destination minus source). All use unit factors and apply the same operation to RGB and alpha. For example, set `blend = GFX_EQUATION_MIN` and `flags = 1 << GFX_EQUATION_SHIFT` for a minimum on MRT0. Even minimum (code zero) requires a present, blendable target. Other built-in drivers reject equation bits.

With `CAP_CUSTOM_BLEND`, set `GFX_FLAG_CUSTOM_BLEND` and select at least one present, blendable attachment with `1 << (GFX_EQUATION_SHIFT + i)`. Selected slots share one `GfxDesc.blend` word. Other slots are opaque. Leave `GFX_BLEND_BITS` clear. Pack `rgb | (alpha << ALPHA_SHIFT)`, where each half is `source_factor | (operation << COMBINE_SHIFT) | (destination_factor << DEST_FACTOR_SHIFT)`. Use `FACTOR_ZERO`, `FACTOR_ONE`, source/destination color or alpha and their complements, or `FACTOR_SRC_ALPHA_SATURATE`. `COMBINE_ADD`, `COMBINE_SUBTRACT` and `COMBINE_REVERSE_SUBTRACT` use those factors; `COMBINE_MIN` and `COMBINE_MAX` ignore them. A zero half writes zero, not the source.

With `CAP_SLOT_BLEND`, pass `&desc.base` from a `GfxBlendDesc` to `new_gfx`. Set `base.blend` to `sizeof(bt.GfxBlendDesc)` (224 bytes), and `base.flags` to `GFX_FLAG_SLOT_BLEND` plus the same nonempty equation selection mask. Pack each selected `blends[i]` independently as above. Unselected slots are opaque. Four more factors are available here: `FACTOR_CONSTANT_COLOR`, `FACTOR_ONE_MINUS_CONSTANT_COLOR`, `FACTOR_CONSTANT_ALPHA`, `FACTOR_ONE_MINUS_CONSTANT_ALPHA`. They read one shared `constants` vector in RGBA order, including on BGRA targets. The driver copies the state at pipeline creation. Do not pass a standalone `GfxDesc` with this size tag.

With `CAP_LOGIC`, use `GFX_FLAG_LOGIC` and a `LOGIC_*` value in `blend` for all color attachments (R8, RGBA8 and BGRA8 UNORM only). The 16 operations act on stored bits: bit `(source_bit << 1) | destination_bit` of the operation selects the result. For example, `LOGIC_XOR` toggles destination bits where the source is one. Logic excludes blending, secondary presets and equation bits. Both extensions respect channel masks, leave clears unchanged and return `ERR_UNSUPPORTED` on other built-in drivers.

Check `CAP_COLOR_MASK` for independent RGBA writes on up to four AMD color targets. In `GfxDesc.flags`, OR `GFX_FLAG_NO_RED`, `GFX_FLAG_NO_GREEN`, `GFX_FLAG_NO_BLUE`, `GFX_FLAG_NO_ALPHA` or `GFX_FLAG_NO_COLOR` shifted left by `4 * attachment_index`. For example, `GFX_FLAG_NO_ALPHA | (GFX_FLAG_NO_COLOR << 4)` preserves target 0 alpha and all of target 1. These are logical channels even for BGRA. Zero flags write every available channel. Masks affect draws, not clears, shader export layout or depth writes. Other built-in drivers return `ERR_UNSUPPORTED` for suppression flags.

On AMD GFX10.3, check `CAP_VRS` before setting `GfxDesc.flags` to include `GFX_FLAG_VRS_2X1`, `GFX_FLAG_VRS_1X2` or `GFX_FLAG_VRS_2X2`. Dimensions are width by height in pixels per fragment. Zero rate bits select 1x1, including after a coarse pipeline in the same pass. Coarse shading shares shader results (including discard decisions) across pixels; use fine shading for pixel-accurate work. Unsupported drivers reject coarse requests with `ERR_UNSUPPORTED`. This is a fixed pipeline rate, not an attachment or per-primitive rate.

For direct and indirect byte indices check `CAP_INDEX_U8` and set `idx_type = IDX_U8`. `first_index` counts elements, not bytes; the index buffer needs only byte alignment. No widening copy is required. Indexed indirect draws use the remaining mapped slab range for the hardware index count; untracked index addresses are rejected.

Use `format_usage` for each required operation, not just the compression family. Check `CAP_INDEXED` before indexed geometry, `CAP_DRAW_INDIRECT` for lists and `CAP_DISPATCH_INDIRECT` for compute grids. Only `CAP_DEVICE_DRAW_COUNT` permits a preceding GPU pass to generate the count and records in the same stream. Use the compute-to-indirect barrier. Host replay requires readable, synchronized arguments. CPU indirect arguments and counts must be in live mapped slabs.

| Driver | Indexed | Indirect draw | Indirect dispatch | Evidence |
| --- | --- | --- | --- | --- |
| CPU | Yes | Host | Host | x86-64 and AArch64 execution, AOT/IR comparison |
| SIM | Modeled | Modeled | Modeled | State and hazard checks, not pixel rendering |
| AMD | Yes | Device count | Yes | Live RDNA2 compute and graphics |
| Adreno | Yes | Host replay | No | Live X1-85 compute, readback and raster on WSL2 |
| Intel | Yes | No | No | Offline index-range and fill packets |
| NVIDIA | No | No | No | Offline fill packets; array draws only |
| Metal | No | Host replay, unindexed and zero-based | No | Darwin build checks |

Intel and NVIDIA `COPY_FILL_U32` encode one device write per word and need sufficient command storage. NVIDIA's release packet addresses 40 bits. These paths do not require a CPU mapping of the destination. A successful static link alone does not establish live feature support.
