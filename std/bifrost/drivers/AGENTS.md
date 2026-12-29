# Bifrost Drivers

- Own native memory layout, texture descriptors, shader lowering, command encoding, and transport; reuse `std/gpu`; never import Ergo.
- Keep freestanding layout code OS-independent; share algorithms and specialize only genuine hardware differences.
- `driver.core` emits its own deps via `emit_once`. Register each family in `static.asm` and `auto.asm`; `tests/test_std_bifrost_live.sh` must resolve every `DriverOps` verb and open routine (including unsupported ABI stubs).
- Keep discovery and opened capabilities consistent. Distinguish indexed draws, host indirect replay, indirect dispatch, and GPU-generated draw counts. Never dereference a device VA as a host pointer. Preserve backend flags, dispatch count, and tail reservations across commands.
- Implement the Core contract: keep `textures.asm` `format_usage` synced with sampler/attachment encodings; advertise only supported ops and reject unsupported combinations explicitly (never silently fall back to simulation or lower quality).
- Verify 6-ABI import/pin safety, compare layouts/bytes/errors against CPU/SIM, then test available hardware; use VAPOR for fault paths and Defogger for emitted command/memory assertions.
