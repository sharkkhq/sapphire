# Bifrost drivers

- Own native memory layout, texture descriptors, shader lowering, command encoding and transport here. Reuse `std/gpu` primitives. Never import Ergo.
- Keep freestanding layout code independent of OS runtimes. Share algorithms; specialize only genuine hardware differences.
- `driver.core` emits its own dependencies with `emit_once`. Register the family in `static.asm` and `auto.asm`. The static link matrix in `tests/test_std_bifrost_live.sh` must resolve every `DriverOps` verb and the selected open routine, including unsupported ABI stubs.
- Keep discovery and opened capabilities consistent through `features.asm`; update `docs/bifrost-capabilities.json` when tracked operations change. Distinguish indexed draws, host indirect replay, indirect dispatch and GPU-generated draw counts. Never dereference a device VA as a host pointer. Preserve suballocation offsets for each compute binding; only a zero VA means unbound. Preserve backend flags, dispatch count and tail reservations across commands.
- Implement the Core contract. Keep `textures.asm`'s `format_usage` in sync with sampler and attachment encodings. Advertise only supported operations and reject unsupported combinations explicitly; never silently substitute simulation or lower quality.
- Check six-ABI import and pin safety. Compare layouts, bytes and errors with CPU/SIM, then exercise available hardware. Use VAPOR for fault paths and Defogger for emitted command and memory assertions.
