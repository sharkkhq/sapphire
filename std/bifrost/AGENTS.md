# Bifrost

Core describes hardware operations. Drivers encode them. Ergo chooses which operations a scene needs.

- Keep `types.asm` data-only. Core owns resources, commands, synchronization, layout queries and presentation contracts. No rendering policy, codecs or vendor encodings.
- Keep static and runtime operations equivalent. Select the driver once; bind directly when the target is known. Do not duplicate the operation list per target.
- Express variation as descriptors and capabilities. One canonical public name per operation. Preserve zero-byte imports, caller storage, explicit errors and bounded writes.
- Ergo users describe scenes, cameras, meshes, materials and lights. Resolve targets, pipelines and bindings for them. Keep OS setup optional and explicit overrides out of the common path.
- Use `ergo_setup.asm` and its `runtime` region for automatic device, surface and pipeline setup. `scene.asm` and `ergo.asm` remain freestanding. `RendererSetup` borrows the window, storage and shader programs; close it before releasing them.
- Asset adapters translate through `std/image`, `std/scene` and `std/storage`. Preserve precision and color space; report unsupported representations and binding failures.
- Exercise the smallest real scene and compare native and reference paths. Run `make sync-hydro-std` after changing Hydro or its imported interfaces.
