# Shader texture slots

A descriptor-table entry and an addressable shader texture are different. `scene.texture2d_bind_table` writes contiguous `Texture2D[]` entries in caller-owned storage, in batches of 16; the batch size is not a slot ceiling. CPU tables may contain null entries: `Texture2D.tex == nil` writes an empty descriptor and does not end the table. The table can be larger than the simultaneously addressable set. `bf.binding_stride` is 48 bytes except Adreno (32 bytes); check the returned stride and buffer size. The CPU driver records the exact extent supplied to descriptor writing, and rejects unknown raw tables rather than guessing from host pointers or slab slack. Direct `bt.Texture.gpu_va` binding to slot 0 remains supported.

## Portable and effective limits

Limits are exclusive; the maximum index is `limit - 1`. A zero limit means unsupported, not an addressable slot zero.

| Stage/path | Effective limit | Maximum index | Limiting implementation |
| --- | ---: | ---: | --- |
| Sapphire assembly declarations / portable `ShaderIr` ordinary `sample2d` and `sample2d_lz` | 256 | 255 | Portable texture field; explicit LOD-zero uses the same ordinary field. |
| Portable `image2d_load/store`, packed comparison and atomic texture operations | 256 | 255 | The low 8 bits address the texture; the following byte holds a virtual register. |
| Portable `gather2d` / `gather2d_lz` | 16 | 15 | The 2-bit component shares the byte with a 4-bit texture index. Assembly explicitly rejects slot 16 before packing. |
| Portable v1 bindless ordinary sampling | 16 | 15 | Legacy CPU v1 encoding uses the low 4 bits; v2 bindless register operands are a separate IR surface. |
| Bifrost CPU vertex/fragment ordinary `sample2d`, `sample2d_lz` | 256 | 255 | The interpreter and native SSE2/AVX2/NEON lowerers execute these operations. Native lowerers encode the validated slot directly. |
| Bifrost CPU vertex/fragment bindless ordinary sampling | 16 | 15 | The interpreter and native lowerers implement the legacy low-4-bit v1 field. |
| Bifrost CPU vertex/fragment gather, comparison, image and atomic texture operations | 0 | none | Not executable by the CPU interpreter or native CPU lowerers; rejected before drawing. |
| Bifrost CPU compute texture operations | 0 | none | `Dispatch` has no texture-table binding. Compute programs referencing textures are rejected at pipeline creation. |
| Bifrost AMD RDNA2/3 | 16 | 15 | RDNA lowering rejects `extra >= 16`; the descriptor table itself can hold more entries. |
| Bifrost Adreno A7xx / direct `std/gpu/adreno/ir3.hydro` | 16 | 15 | IR3 encodes a 4-bit texture index. The driver allocates 1280 bytes for 16 `(16B sampler + 64B memobj)` entries. |
| Bifrost Intel Xe/Gen9/Gen12/Xe2 and NVIDIA SM30/35/50/80 | 16 | 15 | The respective lowerers enforce `MAX_TEXS = 16`. |
| Bifrost Metal / direct `std/gpu/apple/msl.hydro` | 16 | 15 | MSL's 32-bit texture mask is restricted to 16 positions; higher indexes are rejected before encoding. |
| Direct `std/gpu/spirv.hydro` | 4 | 3 | Fixed resource IDs and a 4-bit texture mask implement `t0..t3`; feature flags at bits 16–17 are separate and never enumerated as textures. |
| Bifrost SIM / unknown custom backend | 0 | none | SIM does not execute shader sampling; an unknown backend must provide its own validated limit. Descriptor writing is still possible. |

Hydro's `shader` binding parser is separate: `tools/hydro/shader.asm` checks `slot <= 15` and uses a 16-bit duplicate-binding mask. Use Sapphire assembly shader declarations or portable IR for higher slots, then call Bifrost scene APIs from Hydro. DXIL can encode a wider immediate, but Bifrost's generic native shader limit remains 16 unless a backend explicitly advertises more.

## Query and validation

`std/gpu/shader_ir.hydro` exports `TEX_MAX`, `TEX_GATHER_MAX`, `texture_slot_limit(op)`, and `texture_slot(op, immediate)`. `native_texture_slot(ops, count, limit)` returns `(failed, slot)`: failure is separate from the requested slot, including `0xffffffff`, and zero is a valid index. Direct CPU lowerers validate the portable field before emitting; there is no post-emission machine-code patcher.

`std/bifrost/scene.hydro` exports:

- `texture_slot_limit(dev, stage, op)`: exclusive effective limit; `op=0` queries the backend's general limit.
- `texture_slot_check(dev, stage, op, slot, &out)`: returns `bt.ERR_UNSUPPORTED` for an unsupported slot; `TextureSlotLimit` reports `slot`, `limit`, `stage`, `backend`, and `op` even on failure. `out=nil` still validates.
- `texture_slots_check(dev, stage, &program, &out)`: scans portable IR (including an IR entry in a bundle), reporting the first unsupported slot or the highest valid slot and its operation-specific limit. Native programs are checked at lowering. `PsoCache.slot_info` retains diagnostics when scene PSO creation rejects a portable program; `shader_lower.ResolveDesc.slot_info` optionally receives the same 20-byte layout for native lowering failures.

For example, CPU fragment `sample2d` reports `slot=255, limit=256, stage=2, backend=7` as valid and `slot=256, limit=256, stage=2, backend=7` as unsupported. AMD reports `slot=16, limit=16, stage=2, backend=2` as unsupported. The scene retains the 5-binding layered material layout (slots 0..4) and can place a separate shadow at slot 16 on CPU; slots 5..15 can remain empty. A table can hold 256 CPU entries; a shader may use only a few of them.

`tests/test_bifrost_texture_slots.sh` samples distinct output at slots 15, 16 and 255, tests sparse shadow binding without filler textures, rejects slot 256 through scene PSO creation with all diagnostic fields, checks assembly gather rejection, directly exercises SSE2/AVX2 instruction signatures and native lowerer failures, and runs NEON under QEMU when available. With `BIFROST_LIVE_AMD=1` it also runs the existing live 20-entry descriptor-table regression. Live AMD is intentionally not claimed for slot 16: its current lowering limit is 16, while a 17-entry descriptor table remains supported.
