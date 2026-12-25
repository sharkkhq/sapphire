# Bifrost Core: expanding the hardware contract

**Proposal, not an API reference.** Baseline: `bifrost/engine` at `d7305c78`. See [current capabilities](bifrost.md#driver-contracts), [driver evidence](bifrost-capabilities.json) and [ABI definitions](../std/bifrost/types.asm). Names below describe responsibilities, not a commitment to new public symbols.

**Goal:** expose the full range of graphics, compute, memory and presentation operations that drivers can implement, without making a triangle pay for a ray tracer. Portability means the same operation has the same semantics everywhere it is supported, not that every device has the same limits.

## Design rules

- **Core describes work.** Own resource identity, ranges, capabilities, commands, visibility, completion and errors. Drivers own tiling, descriptors, native state, packet encoding and cache operations. Hydro describes shader requirements. Ergo chooses resources, quality, scheduling and fallbacks. No vendor switches in Ergo or render graph in Core.
- **Add data before verbs.** A cube is a view, not six new texture operations. A resolve is an attachment destination, not a second pass object. Add a command only for genuinely different work, such as building an acceleration structure. No public native extension chains, format-specific methods or string lookups in recording loops.
- **No compulsory object graph.** A shader pair and target signature suffice to create a normal graphics pipeline. No separate descriptor pool, set layout, pipeline layout, render-pass object, framebuffer or per-draw update transaction. A caller can prepare and reuse expensive state, never has to create a cache to draw once.
- **No artificial ceilings.** Use typed `(pointer, count)` spans where cardinality varies. Query actual per-stage, combined, per-format and queue limits, including compiler and driver restrictions. Fixed widths are for real invariants such as an XYZ dispatch grid. Check arithmetic before narrowing; never clamp, truncate or split work silently.
- **Costs and lifetime stay visible.** Zero-byte imports, caller storage, direct static dispatch, no implicit allocation, upload, host replay, wait or shader recompilation. Cheap defaults are deterministic, not guesses. Keep exotic features out of common descriptor sizes and code emitted by ordinary consumers.

## What the caller should see

Illustrative pseudocode, not current Hydro syntax:

```text
# Ordinary draw: same number of operations as today.
pipe = new_gfx(device, { vertex, fragment, color: target.format })
begin_pass(cmd, { color: target, clear: black })
draw(cmd, { pipeline: pipe, vertices, count: 3 })
end_pass(cmd)

# Reuse one reflected signature and caller-owned table across commands.
layout = requirements(device, compute_program)
table = write_bindings(storage, layout, { positions, velocities, ages, ids, output })
dispatch(cmd, { pipeline: simulation, bindings: table, grid })
barrier(cmd, { view: output, from: compute_write, to: fragment_sample })
```

The shorthand denotes typed values compiled to the same descriptors as explicit spans. Names resolve at build time, not via a runtime dictionary. Check every result in real code. The simple draw must not require reflection at runtime or allocate a descriptor table. The second example must work with four independent buffers **and** a writable image where supported; no application reserves a magic buffer slot.

## Starting points and decisions

| Today | Change | Keep |
| --- | --- | --- |
| `Caps` is 64 bytes with a 32-bit flag word. `format_usage` describes individual operations. | Keep hot facts small; query detailed limits and validate combinations before allocation. | Inexpensive feature and format checks. |
| `TextureDesc` includes filtering and wrapping. `TexBinding` selects sampled mips. | Separate allocation, subresource interpretation and sampling. | Whole-resource defaults and borrowing without copies. |
| `Dispatch.buf_va[4]` reserves slot 3 for native image tables. `Draw` has one vertex address and a texture table. | Share counted shader bindings across graphics and compute; separate vertex fetch from shader resources. | Direct fast paths for small fixed signatures and explicit inline constants. |
| `GfxDesc.color_fmt[4]` and `Pass.color[4]` duplicate a ceiling. | One target signature and matching counted attachment views. | Dynamic pass recording, no persistent framebuffer. |
| `Fence` is already monotonic; `Submit` batches commands and waits. | Specify queue scopes, resource ranges, ownership, timeline interoperability and failure. | Do not invent a second semaphore system. |
| `DriverOps` has 32 entries in 256 bytes. | Derive static and dynamic surfaces from one operation list. Keep optional families out of the hot table. | Known targets call directly; runtime targets select once. |

**ABI strategy:** make a coordinated source break rather than introduce parallel `v2` APIs. First inventory all consumers, including hard-coded offsets, generated Hydro, shaders, mocks, tools and examples. Give program metadata and externally exchanged binary records explicit schema identities; reject mismatches before reading changed fields. Rebuild in-tree consumers together for each layout change. Assert size, alignment and offsets on all six ABIs. Do not change GPU indirect argument bytes just because host descriptors change. Retire superseded paths once users migrate.

## Implementation order

Land vertical slices, not a catalog of empty structs. Each slice needs an application, a working implementation and an explicit unsupported path. Steps 1-3 are the foundation. Start synchronization design with step 2; do not ship writable views without the relevant hazards covered. Driver parity and measurements run throughout.

### 1. Discover requirements before committing storage

- [x] Inventory `types.asm`, `core.asm`, `static.asm`, `drivers/features.asm`, native encoders, Hydro lowering and every Ergo work-around. Extend the [matrix](bifrost-capabilities.json) per operation, target generation and queue. Record hardware evidence, encoder, driver mode, Core contract, shader lowering, consumer, test and last live device separately. Unknown is not unsupported; neither enables execution.
- [x] Keep `Caps` for common decisions. Add typed, caller-filled queries for queue families, memory classes, resource limits, supported sample counts, shader stages, subgroup widths/operations, workgroup dimensions and shared bytes, binding budgets, alignment, query precision and surface modes. Use count/required-size queries for variable results; retry if a changing surface outgrows storage.
- [x] Validate complete requests: format + dimension + extent + tiling + use set + sample count + view compatibility. Individual flags do not prove a combination. Return size, alignment, compatible memory, scratch and descriptor requirements without allocation. (Creation-time `TextureDesc` -> `TexReq` unification follows in step 2.)
- [x] Separate native execution, explicit host emulation and model-only behavior. Report the failing field, requested value and effective limit through optional caller diagnostics. Distinguish malformed input, unsupported combinations, insufficient storage, stale resources, timeout and device loss. No partial output on validation failure.

**Exit:** discovery and open agree. A valid format with an invalid usage combination fails before allocation. A driver cannot advertise a shader operation its selected target cannot lower for that path.

### 2. Allocate once, view many ways

- [x] Extend buffers with byte ranges, usage, alignment, typed/structured interpretation and optional device addresses (`BufUsage`, `BufferView`, `buffer_view`, `slice_slab`). Extend textures with dimension (`TexDim.D1..CUBE_ARRAY`), layers, depth, mips, samples, usage and compatible view formats. Distinguish array layers from shrinking 3D depth. Define block rounding, plane extents, row/slice/layer pitch and packed mip tails once (`SubresourceFootprint`, `subresource_footprint` in `std/bifrost/views.hydro`).
- [x] Make views immutable borrowed values: owner and generation (`check_owner_handle` across CPU, AMD, SIM and ResTable drivers), aspect/plane (`TexAspect`), format, base mip/layer and extent (`TextureViewDesc`, `TextureView`, `texture_view`). Support 1D/2D/3D, arrays, cube faces (`cube_face_uv`, `cube_dir_face`) and cube arrays, depth/stencil separation, linear/sRGB pairs and multisample views where legal. Never reinterpret incompatible storage. Specify whole-view shorthand (`VIEW_WHOLE_MIPS` / `VIEW_WHOLE_LAYERS`) separately from empty ranges.
- [x] Separate sampling state (`SamplerDesc`, `validate_sampler`, `encode_sampler`, `ViewBinding`, `write_view_table`): min/mag/mip, per-axis address U/V/W (`AddressMode`), border (`BorderColor`), bias, LOD range, comparison, anisotropy, reduction (`ReductionMode`) and chroma siting (`ChromaSiting`). Support combined zero-allocation encodings with atomic pre-pass validation and explicit extended-wrap marker bit.
- [x] Unify copies, fills, clears, uploads, readback, blits and mip generation around checked regions and footprints (`TexRegion`, `BufferImageCopy`, `ImageBlit`, `validate_buffer_image_copy`, `validate_image_blit`, `copy_buffer_to_view`, `copy_view_to_buffer`, `copy_view_to_view`, `blit_view`, `fill_buffer_view`, `clear_view`, `generate_view_mips` in `std/bifrost/transfers_ops.hydro`). Cover buffer/image combinations, compressed 4×4 edge blocks, planes, overlap hazards, bit copies vs format conversion, filtering and explicit mip generation.

**Exit:** verified in `tests/test_bifrost_views.sh` on dual-arch CPU (`sysv_x64`, `aapcs64`) and live dual-AMD RDNA2 (`RX 6700 XT`, `Radeon 610M`) with zero resource leaks; preserved existing linear and tiled transfer benchmarks (`tests/test_bifrost_mip_live.sh`).

### 3. Bind programs, not hardware slots

- [x] Extend Hydro's slot/uniform reflection into a compact program signature: resource kind, access, shape, scalar type, array length, stage visibility, minimum byte size/alignment, uniform offsets, vertex inputs, varyings and fragment outputs. Merge stages and diagnose incompatible declarations at build/pipeline creation. Allow an explicit equivalent signature for hand-authored programs.
- [x] Compile signatures to driver layouts once. One checked table writer and bounded view serve uniform/storage buffers, sampled and writable images, samplers and arrays. Support reusable tables and cheap changing offsets. Validate compatibility by structural identity, not pointer or hash alone. Keep the native table stride private.
- [x] Implement fixed arrays first, then runtime counts, dynamically uniform and nonuniform indexing, partial binding and resident handles as distinct capabilities. Define missing-slot and out-of-range behavior; never expose stale descriptors. Publish changed tables by generation or disjoint storage, not by overwriting active bytes.
- [x] Remove the public `buf_va[3]` convention. Drivers may still lower a small signature to registers or fixed tables. Extend Hydro/IR and target diagnostics for typed image loads, stores, atomics, array/level selection, explicit LOD/gradients, gather, comparison and format conversion. Keep linear compute views, tiled transfers and native image operations distinct.
- [x] Specify constant snapshots versus borrowed uniform ranges. Preflight table space and command space before advancing either cursor. Reuse one layout across direct, indirect and replayed commands. Let Ergo map material semantics to reflected entries once, not per draw.

**Exit:** run the four-buffer plus image example, then sample the result. Exercise fewer and more than four bindings, actual limit and limit + 1, a shorter rebind, mismatched stages, stale tables and in-flight mutation. Compare CPU reference pixels and AMD output; inspect native instructions. Unsupported targets must reject before writing commands.

### 4. Generalize graphics without persistent pass objects

- [x] Describe vertex attributes and counted streams with formats, offsets, strides, step rates and divisors (`VertexStream`, `VertexAttrib`, `VertexLayout`, `VertexBinding`, `gfx_state.hydro`). Include vertex pulling, index widths, base vertex/instance, topology, restart, indirect stride/count, bounds and zero-work semantics. Direct and indirect paths use identical binding and fetch rules (`cpu.asm` + `cpu_gfx_ex.hydro`, `sim.asm`).
- [x] Match a pipeline target signature (`TargetSignature`) to counted color, depth and stencil views at pass entry (`PassEx`, `ColorAttachEx`, `DepthStencilAttachEx`). Support depth-only, read-only depth/stencil, independent load/store/clear/discard, partial render areas, and transient attachments across CPU, SIM, and live AMD RDNA2 (`amd.asm`). Multi-viewport and multiview remain honestly unadvertised (`max_viewports = 1`, no `GCAP_MULTIVIEW`) until native drivers implement them.
- [x] Cover front/back stencil (`StencilState`, `D32F_S8`), depth bounds/clamp, sample masks, alpha-to-coverage, per-target blend equations and write masks (`BlendState`, `BlendTarget`), blend constants, and dynamic state (`DynamicState`, `set_dynamic_state`, reset at `begin_pass`). Cache keys (`gfx_state_hash`) hash all immutable state and shader bytes, never padding or pointer addresses.
- [x] Implement native sample-major MSAA color/depth allocation (2×/4×) and resolve destinations (`resolve_msaa`, `ColorAttachEx.resolve_tex`, `DepthStencilAttachEx.resolve_tex`) with legal reduction modes (`AVERAGE` with sRGB linear averaging, `MIN`, `MAX`, `SAMPLE0`) on CPU reference and SIM behavioral model; AMD RDNA2 honestly reports `color_sample_counts = 1` and returns `UNSUPPORTED` for MSAA rather than emulating with supersampling.

**Exit:** Verified via `tests/test_bifrost_gfx_state.sh` across CPU x86-64 (AVX2), CPU AArch64 (NEON via QEMU), SIM, and live dual-AMD RDNA2 (RX 6700 XT + Radeon 610M) with zero resource leaks (`res_alive == 0`), plus 1,204 mechanical matrix checks (`tools/check_bifrost_caps.py`).

### 5. Make execution and visibility precise

- [ ] Extend barriers with buffer intervals or image subresources, source/destination stages and access, alias transitions and optional queue transfer. Drivers lower to legal cache/layout operations, widening conservatively when necessary. Keep a whole-stream shortcut. No caller-managed vendor image layouts.
- [ ] Define host map/flush/invalidate ranges, coherence units, readback completion and ownership across graphics, compute, copy and presentation. A barrier is not a fence; queue handoff needs producer release, signal, consumer wait and acquire. A queue wait alone cannot repair missing visibility.
- [ ] Extend existing timeline waits/signals with precise values, progress queries, timeouts, failure propagation, wrap policy and external synchronization. Specify command reset, concurrent recording into disjoint arenas, replay eligibility, reusable sequences and simultaneous submission. Publish sizing for command/upload storage and fail atomically on exhaustion.
- [ ] Cover device-generated counts and grids, conditional execution, predication, multi-draw and dispatch lists. Expose timestamps, calibrated clocks, occlusion, pipeline statistics and availability through ranged query results. Define counter width, reset, conversion, disjoint clocks and nonblocking reads.

**Exit:** compute writes arguments and textures, graphics consumes them, copy reads back, then storage is reused after completion. Run on one queue and across queues. SIM must catch a missing edge, an outstanding second reader, premature reuse and an aliased range while accepting independent mips.

### 6. Scale memory, interop and presentation

- [ ] Extend slabs with placement requirements, budget snapshots, heap compatibility, dedicated allocations, host caching, transient aliasing and explicit residency. Add sparse granularity, mip-tail rules, page bind/unbind batches, residency feedback and completion points. Eviction and streaming policy stay above Core.
- [ ] Import/export compatible memory, planes, modifiers and fence values with explicit ownership, duplication, close and failure rules. Keep OS handles in integration modules. Distinguish zero-copy from explicit conversion paths.
- [ ] Query surface formats, color spaces, present modes, image counts and pacing. Support HDR transfer/metadata, tearing and variable refresh where available, damage regions, acquire/present synchronization, resize, minimization, surface loss and device recreation. Retire old images by completion rather than unconditional device idle.

**Exit:** stream a texture under a caller budget, recycle transient memory safely, resize with frames in flight and recover from simulated surface/device loss. Demonstrate import/export and sparse mapping only on capable hardware.

### 7. Add optional hardware families through the same contracts

| Family | Work that cannot be expressed by ordinary draws alone | Proof before advertising |
| --- | --- | --- |
| Shader execution | Numeric widths and precision, memory scope/order, atomics, subgroup ballots, shuffles, reductions, scans, specialization and linked shader functions | Differential tests across active masks, partial waves, widths and target diagnostics |
| Geometry | Tessellation/geometry stages, transform feedback, task/mesh payloads, mesh dispatch and indirect variants | Verify primitive counts, limits, stage linkage and captured output |
| Ray operations | Acceleration structure sizing, build/update/compact, scratch lifetime, inline queries, ray pipelines, shader records and trace commands | Compare intersections and transforms with a CPU scene, including refits and barriers |
| Raster efficiency | Variable shading rates, rate images, combiners, multiview and attachment-local execution | Compare coverage, invocation counts and bandwidth, not just packet presence |
| Specialized queues | Video decode/encode or cooperative matrix operations where native implementations exist | Reuse resources and synchronization; keep codec policy and inference frameworks outside Core |

These are independent, opt-in families, not prerequisites for a portable raster renderer. Require a concrete device, consumer and validation strategy before freezing each ABI. Do not add placeholder callbacks to every build.

## Lifetime and failure contract

| Value | Earliest safe reuse |
| --- | --- |
| Host descriptor spans and explicitly copied inline bytes | After the consuming call has copied/encoded them; never retain a stack pointer |
| Recorded command bytes, referenced tables, borrowed uniforms, resource backing and query destinations | After every consuming submission completes and no retained recording will replay them |
| CPU mappings written by a device | After producer completion and required host invalidation |
| Aliased transient ranges | After all readers and writers are ordered before the replacement and any alias transition is recorded |
| Acquired presentation image | After presentation releases it through the surface contract, not merely after draw completion |

Validate owner, generation, bounds, access and overlap before publishing output. A failed record leaves the prior command prefix usable. If submission has reached hardware, report its actual disposition rather than claiming rollback. Device loss invalidates dependent generations; recovery is explicit. No implicit wait in destruction.

## Driver rollout

| Driver | First proof | Next gap to close |
| --- | --- | --- |
| CPU x86-64 / AArch64 | Reference views, table bounds, sampling and resolves | Differential shader and raster semantics, not fake device capabilities |
| SIM | Model ownership, lifetimes, range hazards and failure atomicity | Queue timelines, alias reuse, sparse residency and loss injection |
| AMD | Replace the fixed compute image slot on live RDNA2; inspect RDNA3 ISA separately | Native arrays, MSAA, query coverage and live RDNA3 results |
| NVIDIA | Implement indexed fetch and base offsets before advertising them | Native indirect, binding and attachment execution on real devices |
| Intel | Preserve indexed subranges and verify packet fields across generations | Native indirect, transfers and live render checks |
| Adreno | Distinguish host replay from device argument reads | Compute, tile-local pass/resolve behavior and live device tests |
| Metal | Preserve indexed draws, suballocation offsets and inline snapshots | Native indirect, argument tables, timestamps and live Darwin execution |

## Release gates for every slice

1. **Usability:** ship a minimal Core example and an Ergo consumer where appropriate. Compare required objects, calls and bytes with the prior common path. Reject additional mandatory setup for a simple draw or dispatch. Do not require applications to select a vendor, know a slot convention or duplicate shader layouts.
2. **Static checks:** assert ABI layout, stage interfaces, spans, arithmetic and alias constraints in Sapphire/Hydro where knowable. Build all six ABIs, static and runtime dispatch, regenerate affected stdlib outputs and test unsupported target pairs. Keep the capability matrix and guides current.
3. **Behavior:** use VAPOR to vary dimensions, formats, counts, offsets, lifetimes and queue order against CPU/SIM models. Include zero, last legal, one past, wraparound, stale generation, shortened tables and injected allocation failures. Preserve each discovered defect as a regression.
4. **Emitted work:** use Defogger, packet tests and ISA disassembly to verify bindings, offsets, barriers, cache operations and the absence of unexpected copies or waits. Label build, model, packet, mock, offline ISA and live execution separately. Require pixels, bytes or counters for live claims.
5. **Performance:** freeze a parent baseline before implementation. Run paired interleaved old/new builds with identical shaders, data, memory placement and quality; reverse order, separate cold and sustained clocks, and distinguish integrated from discrete devices. Report sample count, median, p95, variability, CPU recording, GPU timestamps, end-to-end latency, bytes copied, peak storage and emitted code/packet size. Compare outputs first. Investigate repeatable common-path regressions beyond measured noise before enabling defaults.

Start with [the existing profiler](../tests/profile_bifrost.py) and [measurement methodology](bifrost.md#performance-and-profiling). Track a triangle, 10,000 independent draws, changing versus reused tables, mixed buffer/image dispatch, scalar/vector mip transfers, MRT/MSAA bandwidth and compute-to-indirect queue handoff. Sweep counts up to real limits; measure creation separately from steady-state reuse. Hardware unavailable means an open verification item, not a passing hardware result.

**First merge target:** steps 1-3 for a single 2D writable mip and four buffers, with the narrow synchronization rules from step 5. Migrate the existing Hydro image-store example and native transfer path, retain the fast buffer-only case, and publish before/after results. This exercises discovery, layout, reflection, recording and execution together before extending the same design to arrays, multisampling and optional hardware families.
