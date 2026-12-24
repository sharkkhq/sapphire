# Bifrost

Core describes hardware operations. Drivers encode them. Ergo chooses which operations a scene needs. Keep [the capability matrix](../../docs/bifrost.md) current; separate live execution from packet and build evidence.

- Preserve painter order and atomic capacity checks for 2D runs. Share miter edges and limit their reach by both adjacent fragment lengths, including partial dashes.
- Keep Canvas picking and batch emission on the same resolved transforms and clips. UV-only animation must preserve resolved layout and restore the caller's page binding. In graph planning, preserve all outstanding reader stages through a write or slot reuse; a barrier mask is not a cross-queue fence.
- Keep particle simulation independent of cameras. Sort transparent billboard indices only. Preserve birth order during compaction, and verify billboard normals against winding for both handednesses and reversed depth.
- Preserve equal-key draw order and LOD payloads. Reuse opaque uniform bindings only within the same frame's pick replay; sort keys are temporary.
- Terrain queries must interpolate the emitted triangles using rounded vertex positions, not the original heightfield.
- Cull only known mesh bounds. Occluders are inscribed opaque volumes, never enclosing bounds. Select detail per camera and keep picking consistent with color.
- Shadow depth is projected Z/W. Divide after interpolation. Apply projected PCF only to the owning spot, without replacing the directional camera. Instance maps use world rows and texture width, not parent bounds or draw count.
- Use reflected Hydro slots and uniform spans. Stack dispatch parameters require `CAP_INLINE_COMPUTE`; never rewrite in-flight mappings. Keep simulation independent of compaction and synchronize before host reads.
- Cluster indices follow enabled-light order. Test against the stock shader and size light storage as `capacity * LIGHT_TEX_ROWS * 4` floats. Keep temporal history distinct from the output, reset on discontinuities and sample outside divergent branches. Use `motion.attachment` to reject history on uncovered pixels; capture rigid transforms only after packing the frame.
- Hydro is the shader source. Keep light packing, uniforms and shader sampling in sync. Borrow immutable `ShaderPair` identities for the full pipeline-cache lifetime.

- Keep `types.asm` data-only. Core owns resources, commands, synchronization, layout queries and presentation contracts. No rendering policy, codecs or vendor encodings.
- Keep static and runtime operations equivalent. Select the driver once; bind directly when the target is known. Do not duplicate the operation list per target.
- Express variation as descriptors and capabilities. One canonical public name per operation. Preserve zero-byte imports, caller storage, explicit errors and bounded writes.
- `format_info` returns immutable block dimensions, bytes per block, sRGB and sampling requirements (nil for unknown formats). Check all required `format_usage(&caps, fmt)` bits (`USAGE_SAMPLE`, `USAGE_LINEAR`, `USAGE_COLOR`, `USAGE_DEPTH`, `USAGE_STORAGE` for linear compute; `storage_image` checks typed texel stride, `storage_view` exposes raw bytes; respect row pitch and barrier before sampling); never infer support from family bits. Ergo creation filters default to auto (nearest on point-only formats); reject unsupported explicit filtering before allocation; use `NEAREST_FILTER` for explicit nearest. Use `binding_view` for checked descriptor ranges, not the allocation budget. Keep `ForwardMaps` and stock shaders synchronized (instances 0, shadow 1, lights 2).
- Ergo users describe scenes, cameras, meshes, materials and lights. Resolve targets, pipelines and bindings for them. Keep OS setup optional and explicit overrides out of the common path.
- Use `ergo_setup.asm` and its `runtime` region for automatic device, surface and pipeline setup. `scene.asm` and `ergo.asm` remain freestanding. `RendererSetup` borrows the window, storage and shader programs; close it before releasing them.
- Geometry builders use `<shape>_geometry` and reserve vertices and indices together through `scene.allocate_geometry`. Keep shared writers in the standalone `geometry` region. Choose picking by capabilities (`set_pick_pipeline` / `set_textured_pick_pipeline`), not device kind.
- Stage post-processing bindings before retiring live targets. Reserve a distinct uniform slot per queued pass; reject over-budget updates without changing the chain.
- Asset adapters translate through `std/image`, `std/scene` and `std/storage`. Preserve precision and color space; report unsupported representations and binding failures. For textured MEX scenes, supply a pool and `MATERIAL_TABLE_BYTES` per material. `out_tex_count` tracks caller-owned textures even on partial loads.
- Exercise the smallest real scene and compare native and reference paths. Run `make sync-hydro-std` after changing Hydro or its imported interfaces.
