# RDNA 2 feature audit: RX 6700 XT and Radeon 610M

Snapshot: Sapphire `844dd783`, Linux `7.3.8-4-omarchy`, Mesa RADV `26.3.1-arch1.3`, Vulkan 1.4.363. Both adapters use Linux `amdgpu` and the **same** [native AMD Bifrost driver](../std/bifrost/drivers/amd.asm) and [RDNA 2 backend](../std/gpu/backend_gpuamd_rdna2.asm). Sapphire submits directly through DRM, not RADV. Implement common features once; select limits and exceptions per opened device.

This compares application-visible feature families, not every ISA encoding or Vulkan extension. **Hardware** below means PCI, kernel IP discovery, DRM ring masks or ROCm topology. **RADV** means a working driver advertises the operation on this adapter; it may involve shaders, firmware or emulation, not a dedicated unit. **Sapphire** means an end-to-end native Core path, not a register name, raw shader blob, CPU implementation or offline decoder. The hardware inventory is a snapshot; the matrix includes the native integration results listed below.

## Installed devices

| Observation | RX 6700 XT | Radeon 610M (Ryzen 9 7950X) |
| --- | --- | --- |
| PCI, revision | `03:00.0` `1002:73df` c1, XFX QICK 319 | `12:00.0` `1002:164e` c1, Raphael |
| DRM at audit time | `card1`, `renderD128`, DP-3 connected | `card0`, `renderD129`, no connected display |
| ROCm target / kernel GC IP | `gfx1031` / 10.3.2 | `gfx1036` / 10.3.6 |
| Compute units / shader engines | 40 / 2 | 2 / 1 |
| L2 / GPU L3 reported by ROCm | 3 MiB / 96 MiB Infinity Cache | 256 KiB / none reported |
| Memory | 12 GiB board VRAM; 11.98 GiB reported, all CPU visible | 512 MiB reported carve-out plus shared system memory |
| GFX / compute ring masks | `0x1` / `0xf` | `0x1` / `0xf` |
| SDMA IP / available ring mask | 5.2.2 / `0x3` | 5.2.6 / `0x1` |
| Video IP (sysfs `UVD`) | 3.0.0 and 3.0.1 | 3.1.2 |
| VCN decode / encode / JPEG masks, DRM instance 0 | `0x1` / `0x1` / `0x1` | `0x1` / `0x1` / `0x1` |
| Display IP (sysfs `DMU`) | 3.0.0 | 3.1.5 |

GC IP revisions and LLVM/ROCm target suffixes are different namespaces. Do not derive one from the other. Ring masks are submission options, not guaranteed simultaneous throughput. In particular, two video IP entries do not prove two usable decode queues. Render node numbering can change; match PCI identity.

Both RADV devices listed the same 247 device extension names. Two important Boolean properties differed despite that identical list:

| RADV property | 6700 XT | 610M | Consequence |
| --- | --- | --- | --- |
| `fragmentShadingRateWithShaderDepthStencilWrites` | No | Yes | Do not combine coarse shading with shader depth/stencil output on the discrete path by default. |
| `conservativeRasterizationPostDepthCoverage` | No | Yes | Do not assume post-depth coverage is available with conservative rasterization on both. |

Neither combination is exposed by Bifrost today. Treat these as driver-reported restrictions, not proof of a physical difference. The 6700 XT has much more compute and cache, not a strict superset of the integrated device's API capabilities.

## Shared feature matrix

The middle column is the baseline on **both** devices. The last column describes the gap relative to Sapphire, not a request to reproduce Vulkan. See [Core types and DriverOps](../std/bifrost/types.asm), [AMD caps](../std/bifrost/drivers/amd.asm#L1807), [graphics state](../std/gpu/amd/gfx.hydro), [compute packets](../std/gpu/amd/compute.hydro), [ShaderIR](../std/gpu/shader_ir.hydro) and [RDNA lowering](../std/gpu/amd/rdna.hydro).

| Area | Hardware or RADV baseline | Sapphire today and missing work |
| --- | --- | --- |
| Dispatch | 1,024 invocations/group, 64 KiB shared memory, subgroup sizes 32 and 64 | Direct and indirect dispatch, shared memory and barriers; caps match 1,024. Wave32 compute supports `subgroup_ballot`, `subgroup_broadcast_first` and indexed `subgroup_shuffle`, plus predicate reduction (`subgroup_count`) and exclusive scan (`subgroup_exclusive_count`). Wrapping `u32` addition supports reduction (`subgroup_add`) and both prefix scans (`subgroup_inclusive_add`, `subgroup_exclusive_add`). `f32` has the corresponding `subgroup_fadd`, `subgroup_inclusive_fadd` and `subgroup_exclusive_fadd`. Unsigned `subgroup_umin` / `subgroup_umax` and signed `subgroup_smin` / `subgroup_smax` support reductions and both prefix scans, as do `subgroup_fmin` / `subgroup_fmax` for `f32`. No Wave64 selection or clustered operations. |
| Arithmetic | FP16/32/64, INT8/16/32/64, accelerated signed and unsigned 8-bit dot products | Native `dot4_i8` and `dot4_u8` packed byte multiply-accumulate in Sapphire shaders and ShaderIR, half packing/conversion and math intrinsics. Missing general typed narrow/wide arithmetic and packed half arithmetic. Do not infer matrix cores from dot support. |
| Atomics | 64-bit buffer and image atomics, storage image reads/writes | Buffer atomics including u32 add/CAS. No general 64-bit atomic or storage-image binding, layout, load/store and atomic contract. RADV reports **false** for `shaderBufferFloat32AtomicAdd`; an IR operation is not proof of native support. |
| Draw submission | Indexed, indirect count, conditional rendering, device-generated commands | Indexed u8/u16/u32, instancing, indirect lists and GPU-generated counts. Check `CAP_INDEX_U8` for byte indices. Missing query-driven predication and general GPU-generated state/command sequences. |
| Geometry | Geometry shaders, tessellation up to 32 control points, transform feedback, task/mesh stages (256 mesh output vertices and 256 primitives) | Legacy Wave32 VS/PS plus compute. No hull/domain, geometry, stream output, NGG mesh/task pipeline or matching stage ABI. Mesh support in RADV does not imply a separate mesh unit. |
| Ray tracing | RDNA 2 ray intersection acceleration; RADV acceleration structures, ray queries and ray pipelines | No BVH build/update or traversal contract, intersection lowering, ray stages or shader binding tables. CPU ray/box picking is unrelated. Start with inline queries before a full pipeline. |
| Rasterization | 16 viewports, 8 multiview views, non-solid fill, wide lines, depth clamp, clip/cull distances, conservative rasterization | Triangle lists, strips and fans, line lists and strips, points, wireframe, wide lines, depth clamp, culling, scissor and one viewport. Missing user clip/cull distances, viewport arrays, layered/multiview output and conservative mode. |
| Variable rate shading | Pipeline, primitive and attachment rates; maximum fragment 2x2, attachment texel 8x8 | [Fixed pipeline rates](../std/gpu/amd/gfx.hydro) at 1x1, 2x1, 1x2 and 2x2 on GFX10.3 (`CAP_VRS`). No rate image, per-primitive output or configurable combiners. |
| Multisampling | Color/depth sample counts 1/2/4/8, sample shading and programmable sample locations | Single-sample attachments. No multisample layout, coverage masks, sample-frequency shading, alpha-to-coverage or native resolves. FXAA and a four-tap shader are not MSAA. Check formats individually. |
| Color and blending | 8 color targets, independent blend, dual source, logic operations | Four MRT slots with independent RGBA write masks (`CAP_COLOR_MASK`). All four independently select opaque, alpha, premultiplied or additive blending (`CAP_INDEPENDENT_BLEND`) on blendable formats. `CAP_BLEND_EQUATIONS` adds per-target min, max, subtract and reverse subtract with unit factors. `CAP_CUSTOM_BLEND` supports separate RGB/alpha operations and factors on selected slots. `CAP_LOGIC` supports 16 logic operations on R8/RGBA8/BGRA8 UNORM. `CAP_SLOT_BLEND` adds independent custom words per slot and constant RGBA factors. Missing slots 4-7 and dual source. Raising `max_mrts` alone would break the contract. |
| Depth/stencil | D16, D32F, combined depth/stencil, depth bounds | D32F, comparison, write control and bias. Missing stencil planes, front/back stencil ops/masks, depth bounds, additional formats and depth mip chains. |
| Image views | 16,384 maximum 2D dimension, 8,192 array layers, cubes/cube arrays and volumes | AMD validates 2D dimensions and rejects `TextureDesc.depth > 1` before allocation. CPU supports volumes. No complete native volume, cube, array, layer or mip-view path. Multi-mip color attachments are [rejected](../std/bifrost/drivers/amd.asm#L3664). |
| Sampling | 16x anisotropy, gather, comparison, border and mirror addressing, LOD controls | 2D sampling, bindless tables, min/mag/mip selection and up to 16x anisotropy. `CAP_SAMPLER_STATE` adds independent U/V addressing (repeat, clamp, mirrored repeat, border), transparent black, opaque black or opaque white borders, fractional LOD range and signed bias. Classic RDNA2 shaders support per-channel 2D gather and explicit LOD-zero sampling and gather. Classic RDNA2 also supports all eight sampler comparisons, hardware PCF and comparison gather. Bindless comparison operations and automatic conversion of manual shadow taps are not implemented. |
| Render target formats | Optimal tiling supports R8 UNORM, RG16F, RGBA32F, RGBA8 sRGB/SNORM, RGB10A2 and R11G11B10 float as color attachments | AMD [format_usage](../std/bifrost/drivers/textures.asm) exposes all seven as linear, single-mip color targets alongside RGBA8, BGRA8, R32U, RGBA16F and R32F. RGB10A2 and R11G11B10F use packed half shader exports and native color conversion. Blending is limited to MRT0. |
| Block compression | BC family including BC2, signed BC4/5 and signed BC6H | Native BC1-7 sampling, including sRGB BC1/2/3/7, signed BC4/5 and signed BC6H. Supply pre-encoded blocks; sampling does not imply a host encoder. Neither GPU advertises ASTC LDR or ETC2; ASTC conversion is not a missed native feature. |
| Surface bandwidth | RDNA 2 color/depth metadata and fast clears | Linear color, tiled `SW_4KB_S` mip trees and `SW_64KB_Z` depth exist. [DCC](../std/bifrost/drivers/amd.asm#L1034) and [HTILE](../std/gpu/amd/gfx.hydro#L4782-L4784) disabled. Missing metadata allocation, metadata clears, transition/decompression rules and compatible export. BC texture compression is separate. |
| Memory and binding | Device addresses, descriptor indexing, sparse buffers and sparse 2D/3D residency, aliasing | Slabs, mapped/local memory, device addresses, bindless access and DMA-BUF export. No general sparse page bind/unbind, residency feedback, typed image views or external modifier negotiation. Hardware cache use is automatic, not a missing Infinity Cache switch. |
| Queues and transfers | Four compute ring choices plus dedicated SDMA ring(s) | Async compute and GFX exist, but [submission selects ring 0](../std/gpu/backend/amd_drm.asm#L567). Copies use [PM4 DMA_DATA](../std/bifrost/drivers/amd.asm#L1261), not SDMA. No independent transfer queue, tiled transfer engine, general image blit or multi-compute-ring scheduling. |
| Synchronization | Timeline semaphores and external semaphore FDs via the Linux stack | Barriers, batch submit, fences, polling and waits exist. No Core submission dependency graph with GPU-side timeline waits/signals or explicit external semaphore import/export. Required for predictable cross-engine overlap. |
| Visibility and profiling | Precise occlusion, pipeline statistics, timestamps, conditional rendering | Timestamps and profiling exist. Missing application query pools, visibility/statistics results and conditional draws. Defogger has separate SQTT/SPM tooling; its [display guard](../tools/defogger/capture/gpuperf/guard.asm) excludes the currently connected 6700 XT. No live counter capture attempted. |
| Media | VCN rings; RADV decode H.264, H.265, VP9, AV1; encode H.264 and H.265; DRM JPEG ring | No native VCN/JPEG session, bitstream, reference-surface or queue integration. Not AV1 encode. Codec profiles, bit depth, resolution and concurrency need separate queries/tests. A media backend is distinct from graphics PM4. |
| Presentation | Display engines on both; only the discrete GPU drives a connected output here | [Wayland DMA-BUF and SHM presentation](../std/bifrost/window_present.asm) exist. No Core HDR metadata/color-space or adaptive-sync control. HDR16F rendering is not HDR scanout. VRR, HDR, DSC, link modes and planes depend on connector, sink, KMS and compositor; not established as usable by this audit. |

## Implementation order and verification

1. **Extend validated image usage.** The 2D and attachment guards are in place. The audited color formats are implemented. Add stencil planes and operations next.
2. **Unlock compute and rendering together.** Add typed storage images, mip/layer views and subgroup operations. These enable GPU mip generation, depth pyramids, compaction and image processing without introducing new shader stages. Check format-specific usage, barriers and readback before advertising each path.
3. **Measure bandwidth and overlap separately on each GPU.** Compare local versus mapped allocations, then prototype SDMA with explicit dependencies against existing PM4 copies. Measure end-to-end latency and overlap, not just submission time. On shared memory a copy may be avoidable. Evaluate DCC/HTILE only with metadata-aware clears, copies, sampling and export tests.
4. **Choose larger features by workload.** Attachment VRS, visibility queries and MSAA are independent raster projects. Mesh/NGG, ray tracing and media each require a new execution contract; do not bundle them into a single capability flag.

For the volume-descriptor mismatch, **Sapphire** can reject a constant unsupported dimension with a backend-specific precondition, but dynamic descriptors still need a runtime guard. **VAPOR** can vary depth 0/1/2, mip count and backend, checking rejection or distinct slice readbacks and allocation size. **Defogger** can compare requested extent with the emitted image descriptor and mapped range; bytes alone cannot recover a discarded source dimension. Apply the same three checks to new usages. Keep [PM4 verification](../std/gpu/amd/pm4_verify.hydro) in step with new packets; SDMA and VCN need their own validators.

## Native integration evidence

- `tests/test_std_bifrost_live.sh` checks exact clear and opaque triangle pixels on both devices for all seven new formats with PM4 validation, plus additive blending for RGB10A2 and R11G11B10F. `tests/test_bifrost_amd_arb_width.sh` covers clear-only MRT passes, row padding, mismatched pipelines and nonuniform RGBA16F clears. Repeated dwords use DMA fill; wider pixels use a 16-byte seed and synchronized non-overlapping DMA copies. These checks do not establish accuracy for every blend mode or peak bandwidth.
- Sapphire checks table lengths and register contracts, but dynamic clear values and attachment order require runtime checks. VAPOR can compare clear-only and drawn passes against packed reference pixels, including negative red and differing half pairs. Defogger can check `CB_COLOR*_INFO`, export masks and DMA bounds against those pixels; decoding must preserve number type as well as channel width.
- `TMPDIR=/tmp bash tests/test_bifrost_250_bcn_premipped.sh` exercised four mip levels on both GPUs, including exact RGB10A2 and R11G11B10F filtered samples, BC2 linear versus sRGB, signed BC4/5/6H, mirrored repeat and transparent-black border. The latter draws used direct and indirect u8 indices with nonzero `first_index`. CPU runs checked volume allocation and unsupported formats. The descriptor test covers the 14-bit GFX10.3 linear pitch (`PITCH_MSB:DEPTH`).
- `TMPDIR=/tmp bash tests/test_vapor_bifrost_amd.sh` compared all 65,536 compute outputs against scalar byte-dot, ballot, vote count, exclusive prefix count, first-active-lane and indexed shuffle results on each GPU. A high-bit-only predicate checks full participation; inside the odd-column branch, only lanes 3, 7, ... vote. The shuffle reverses rows and odd columns within each wave, including lane indices above 31. Integer sums and both scans use overflowing inputs and a second mask with lanes 0, 15, 16 and 31 inactive. Before adding the floating-point cases (`ac2fa65e`), both runs per device returned `ad9467c97f49441f`; a separate 8x2 partial-wave run returned `120def7d35df58fd`. Sapphire rejects graphics-stage and unsupported target use. The WP5 standalone contract fixture catches accidental dependencies on unemitted regions. `tests/test_gpu_shader_ir_v2.sh` checks both lowerers against LLVM, including EXEC restoration before the destination write. Defogger can check load waits and instruction provenance; proving lane participation also needs the runtime EXEC mask, covered here by VAPOR's scalar comparison. These are correctness and instruction-selection results, not peak-throughput measurements.
- Sapphire checks descriptor table positions against the format enum. Dynamic dimensions, pitch and address alignment require runtime checks. VAPOR exercises rejected descriptors and a valid pass immediately after rejection. Defogger can inspect `INDEX_TYPE`, buffer addresses, sampler fields and VOP3P encodings; confirming the original requested mode still needs source or trace context.

GPU timestamps around the 256x256 dispatch in the VAPOR fixture (six runs of 256 samples after 32 warmups, rotating variant order) measured the following median / p95 in microseconds. The coordinate control computes the same four count results using the known fixed pattern; it cannot replace votes on arbitrary data. The original shader omits those outputs. These are whole dispatches, not instruction latencies.

| GPU | Original | Coordinate control | Native counts |
|---|---:|---:|---:|
| RX 6700 XT | 18.80 / 20.72 | 19.20 / 21.80 | 19.80 / 21.45 |
| Radeon 610M | 12.52 / 13.04 | 16.72 / 17.20 | 19.76 / 20.28 |

In a separate paired comparison (same sample counts, alternating order), each software count used a ballot followed by parallel bit counting with shifts, masks and a multiply. Prefix counts additionally masked off the current and higher lanes. Both variants passed the same pixel oracle. Median / p95 dispatch times in microseconds were 23.84 / 24.05 software versus 19.76 / 20.00 native on the 6700 XT, and 37.04 / 37.60 versus 19.76 / 20.28 on the 610M. The timing variants were temporary instrumentation, not part of the deterministic trace test.

For wrapping integer addition, each 256x256 dispatch added one operation to the count fixture above. Both variants used the same inputs (`0x8173abcd ^ byte_offset`) and passed the same scalar readback. The shuffle control used five XOR exchanges for reduction or five guarded prefix steps for scans. Native code uses four zero-boundary DPP row shifts, then combines the two row totals or propagates the first row's carry. It needs one scratch VGPR and no LDS. The six variants ran in alternating forward/reverse order for six rounds with 32 warmups and 256 measured dispatches per variant per round (temporary GPU timestamp instrumentation).

| GPU | Operation | Shuffle median / p95 (us) | Native median / p95 (us) |
|---|---|---:|---:|
| RX 6700 XT | Sum | 21.76 / 23.04 | 20.76 / 23.36 |
| RX 6700 XT | Inclusive | 22.28 / 25.48 | 20.76 / 26.60 |
| RX 6700 XT | Exclusive | 22.36 / 26.48 | 20.72 / 26.40 |
| Radeon 610M | Sum | 25.84 / 26.36 | 23.20 / 23.72 |
| Radeon 610M | Inclusive | 26.76 / 27.28 | 23.28 / 23.80 |
| Radeon 610M | Exclusive | 27.00 / 27.52 | 23.28 / 23.76 |

A second six-round run rotated each variant through every position, balancing the preceding variant as well. Native medians beat shuffle in all six rounds on each GPU for each operation. Per-round savings for sum / inclusive / exclusive were 1.00–1.12 / 1.48–1.64 / 1.48–1.68 us on the 6700 XT and 2.64–2.72 / 3.48 / 3.72–3.80 us on the 610M. The 6700 XT's sum and inclusive p95 were higher than shuffle in the first run but lower in the second; tail latency was less consistent than the median.

### Wave32 floating-point addition

`tests/test_vapor_bifrost_amd.sh` checks signed eighths in full and sparse waves, including an in-place exclusive scan where the last input is 2^30 and the correct prefix is 31.0, not 0.0. Both devices produced `7d5bfddcc74028ab` twice, with no detected GPU faults.

Both lowerers use four DPP addition steps and one scratch VGPR. Reduction combines the row totals with `v_add_f32_e64` (10 instructions total); inclusive scan propagates the lower row's carry (11 instructions). Exclusive scan shifts the rounded row prefixes **before** propagating the carry (12 instructions), avoiding subtraction of the caller's input. `llvm-mc` accepted the two scalar sources of the final reduction add on both gfx1031 and gfx1036. A separate output-capacity sweep checked 1,419 combinations of code and provenance limits across integer and float operations, including the longer exclusive scan. Temporary 16- and 32-lane VAPOR variants matched a binary32 model for three mixed-magnitude vectors each, including cancellation and a final-lane NaN supplied only to exclusive scan.

GPU timestamps below measure a **whole 256x256 dispatch**, not instruction latency. Temporary variants of the integer fixture at `ac2fa65e` added one collective or a chain of four, feeding each result into the next. Inputs were `(1 + (x & 7)) / 4`, so both the five-step shuffle controls and native operations had exactly representable results. Each variant checked every pixel against a scalar reference. The exclusive control shifted the inclusive result with an extra shuffle and zeroed lane 0. Two sets of six rounds rotated all twelve variants through every order position, with 32 warmups and 256 measured dispatches per round (3,072 samples per variant per GPU). Values are median / p95 microseconds for the first set.

| GPU | Operation | 1x via shuffles | 1x native | 4x via shuffles | 4x native |
|---|---|---:|---:|---:|---:|
| RX 6700 XT | Sum | 27.88 / 28.08 | 27.00 / 27.76 | 32.40 / 32.64 | 29.20 / 29.84 |
| RX 6700 XT | Inclusive | 28.40 / 28.56 | 26.96 / 27.12 | 34.48 / 35.96 | 29.24 / 30.04 |
| RX 6700 XT | Exclusive | 28.84 / 31.12 | 27.08 / 27.28 | 36.24 / 39.16 | 29.64 / 34.72 |
| Radeon 610M | Sum | 51.40 / 51.92 | 49.52 / 50.04 | 65.60 / 66.08 | 58.88 / 59.44 |
| Radeon 610M | Inclusive | 52.36 / 52.88 | 49.44 / 50.00 | 69.76 / 70.28 | 58.80 / 59.36 |
| Radeon 610M | Exclusive | 53.76 / 54.32 | 50.00 / 50.56 | 75.32 / 75.80 | 60.80 / 61.32 |

Native four-operation chains had lower median times than shuffle in every paired round. In the second set, the 6700 XT's four-operation native medians were 25.00 / 24.60 / 24.76 us versus 27.44 / 28.48 / 29.56 us for shuffle. Its single sum and inclusive scan each lost one round. On the 610M the chained medians changed by at most 0.04 us. Compare within a set: these shaders also run the earlier integer and vote workload.

### Wave32 unsigned minimum and maximum

Both lowerers use one scratch VGPR and no LDS. Inverting active inputs before zero-masking and complementing the final maximum gives unsigned minimum, including an all-ones empty prefix. The reduction / inclusive / exclusive paths take 12 / 12 / 13 instructions for minimum and 10 / 11 / 12 for maximum. A dense 64-scan regression in `tests/test_gpu_shader_ir_v2.sh` guards the output allocation in both paths: a single exclusive minimum takes 21 dwords, exceeding the former 16-dword budget. Contracts alone do not check this sizing relationship; it fails before Defogger can inspect a binary.

`tests/test_vapor_bifrost_amd.sh` exercised in-place operations, high-bit inputs and sparse participation with inactive lanes 0, 15, 16 and 31. Both devices returned `a8af2e234d8f2bd6` twice. A temporary 8x2 variant with a 16-lane scalar oracle and adjusted dispatch returned `79a2de6bd7c1bbb8` twice on both, with no reported kernel faults in either test.

Temporary timing variants of the VAPOR fixture used a dedicated 256x256 shader with 8x8 groups. Each step XORed the previous result (initially zero) with `pixel_index * 0x9e3779b9` modulo 2^32. All variants checked all 65,536 final values against a scalar model. The shuffle control used five XOR exchanges for reductions and five shifts with source lanes clamped to zero for inclusive scans (repeating lane zero cannot change an extremum). Exclusive scans shifted once more and set the first lane to the identity. Six rounds rotated the starting variant and reversed alternate rounds, with 32 warmups and 256 measured dispatches per variant per device per round. GPU timestamp median / p95 in microseconds, whole dispatch:

| GPU | Operation | 1x shuffle | 1x native | 4x shuffle | 4x native |
|---|---|---:|---:|---:|---:|
| 6700 XT | Min | 19.16 / 19.32 | 18.60 / 18.72 | 24.08 / 24.20 | 20.32 / 20.48 |
| | Inclusive min | 19.28 / 19.44 | 18.56 / 18.72 | 24.40 / 24.56 | 20.24 / 20.36 |
| | Exclusive min | 19.72 / 19.88 | 18.56 / 18.76 | 26.12 / 26.28 | 20.72 / 20.88 |
| | Max | 19.20 / 19.36 | 18.52 / 18.72 | 24.08 / 24.20 | 20.08 / 20.20 |
| | Inclusive max | 19.32 / 19.48 | 18.56 / 18.72 | 24.44 / 24.60 | 20.04 / 20.20 |
| | Exclusive max | 19.68 / 19.84 | 18.56 / 18.72 | 26.16 / 26.32 | 20.48 / 20.64 |
| 610M | Min | 14.12 / 14.68 | 11.72 / 12.28 | 31.72 / 32.24 | 21.84 / 22.36 |
| | Inclusive min | 14.72 / 15.28 | 11.80 / 12.32 | 33.36 / 33.84 | 21.80 / 22.32 |
| | Exclusive min | 16.24 / 16.76 | 12.20 / 12.72 | 40.28 / 40.76 | 24.20 / 24.72 |
| | Max | 14.16 / 14.68 | 11.60 / 12.16 | 32.16 / 32.72 | 21.48 / 22.04 |
| | Inclusive max | 14.72 / 15.24 | 11.52 / 12.04 | 33.84 / 34.36 | 21.36 / 21.84 |
| | Exclusive max | 16.24 / 16.80 | 12.04 / 12.56 | 40.28 / 40.76 | 23.36 / 23.88 |

Native medians were lower in every paired round. An earlier run used guarded shuffles instead of clamped indices, increasing the four-step exclusive maximum control to 28.36 us (6700 XT) and 48.76 us (610M). The table uses the faster control. These isolated workloads are not directly comparable with the mixed shaders above.

`tests/bench_bifrost.sh` measured the existing 1,000-draw lit PBR workload at 1080p with three frames in flight at 0.278 ms/frame (6700 XT) and 1.002 ms/frame (610M) in one run. This offscreen workload is a reference for the shared driver path, not a before/after comparison or a benchmark of the new instructions.

### Wave32 signed minimum and maximum

Both RDNA2 paths map signed comparisons to unsigned maximum with a literal XOR before masking inactive lanes and another after restoring EXEC. The mask is `0x80000000` for maximum and `0x7fffffff` for minimum. The empty exclusive prefix decodes to that same mask. Reduction / inclusive / exclusive take 12 / 12 / 13 instructions (22 / 21 / 23 dwords), one scratch VGPR and no LDS.

`tests/test_vapor_bifrost_amd.sh` alternates full and sparse waves with signed limits on either side of the row boundary. Each wave contributes one selected signed result so two sign-bit errors cannot cancel. Both GPUs returned `8ffc43444bbcdfac` twice. Static contracts do not prove pixel comparisons; the scalar VAPOR oracle checks results, while Defogger provenance can localize a mismatched instruction or literal.

The isolated timing experiment used the unsigned experiment's inputs, 8x8 groups and shuffle topology, with signed comparisons. Six rounds rotated the starting workload and alternated native/shuffle order. Each variant ran 32 warmups and 256 measured dispatches per GPU per round, checking all 65,536 final outputs against a signed scalar model. Whole-dispatch GPU timestamps, median / p95 in microseconds:

| GPU | Operation | 1x shuffle | 1x native | 4x shuffle | 4x native |
|---|---|---:|---:|---:|---:|
| 6700 XT | Min | 19.16 / 19.32 | 18.56 / 18.72 | 23.92 / 24.04 | 20.52 / 20.68 |
| | Inclusive min | 19.28 / 19.40 | 18.52 / 18.68 | 24.32 / 24.48 | 20.24 / 20.44 |
| | Exclusive min | 19.64 / 19.84 | 18.56 / 18.68 | 26.12 / 26.32 | 20.64 / 20.76 |
| | Max | 19.12 / 19.28 | 18.52 / 18.72 | 23.96 / 24.08 | 20.56 / 20.68 |
| | Inclusive max | 19.24 / 19.44 | 18.52 / 18.68 | 24.32 / 24.44 | 20.28 / 20.44 |
| | Exclusive max | 19.64 / 19.76 | 18.52 / 18.68 | 26.16 / 26.32 | 20.64 / 20.76 |
| 610M | Min | 13.92 / 14.52 | 12.04 / 12.60 | 31.88 / 32.44 | 23.68 / 24.28 |
| | Inclusive min | 14.56 / 15.08 | 11.68 / 12.24 | 33.24 / 33.80 | 22.08 / 22.64 |
| | Exclusive min | 16.16 / 16.72 | 12.16 / 12.76 | 40.12 / 40.68 | 23.92 / 24.52 |
| | Max | 13.92 / 14.48 | 12.04 / 12.60 | 31.84 / 32.40 | 23.68 / 24.28 |
| | Inclusive max | 14.56 / 15.12 | 11.68 / 12.24 | 33.24 / 33.80 | 22.08 / 22.64 |
| | Exclusive max | 16.16 / 16.72 | 12.16 / 12.76 | 40.16 / 40.68 | 23.92 / 24.52 |

Native won every isolated paired median. A separate 8x2 test (16 active lanes per workgroup) also matched the scalar model for every operation and chain length on both GPUs.

When all six results are needed **from the same input**, avoid six redundant scans: with a known active pattern, shuffle the last and preceding active lanes of each native inclusive scan, substituting the identity at the first lane. A separate mixed VAPOR shader repeated full and stride-four sparse operations nine times. Across all six orderings (same warmup/sample counts), median times for six independent native operations / shared shuffle scans / native inclusive scans with shared shuffles were 82.56 / 75.28 / 72.40 us on the 6700 XT and 658.64 / 444.00 / 435.00 us on the 610M. All three produced identical pixels. The hybrid is an explicit shader pattern, not automatic compiler fusion; it requires known active source lanes. The 6700 XT had noisy tails (158.00 us hybrid p95).

### Wave32 floating-point minimum and maximum

`subgroup_fmin` / `subgroup_fmax` and their `inclusive_` / `exclusive_` variants use one scratch VGPR and no LDS. Each active input is combined with positive / negative infinity before widening EXEC. Inactive lanes receive that identity. The four DPP row steps preserve out-of-bounds destinations rather than injecting zero. Exclusive scans explicitly seed lanes 0 and 16 before applying the row carry. Total / inclusive / exclusive use 12 / 13 / 16 instructions (21 / 21 / 27 dwords). Both lowerers use the same encoder.

Temporary instrumentation of `tests/test_vapor_bifrost_amd.sh` compared a 256x256 dispatch (8x8 groups) against five XOR shuffles for totals or five guarded shifts for inclusive scans, plus a previous-lane shuffle and identity selection for exclusive scans. Inputs were `s32_to_f32(byte_offset * 0x9e3779b9)` with wrapping multiplication. The four-operation chain added `1.0` between results. All 65,536 outputs matched across variants and GPUs. A separate scalar comparison covered sparse masks, a 16-lane workgroup, a lone active lane 31, both zero signs, infinities, quiet and signaling NaNs, and all-NaN waves.

Whole-dispatch GPU timestamps in microseconds, median / p95 (six rounds, rotating workloads and alternating variant order, 32 warmups then 256 samples each). Native medians won every pair. These are not isolated instruction latencies; for a single operation the 6700 XT saved only 0.60–1.40 us.

| GPU | Operation | 1x shuffle | 1x native | 4x shuffle | 4x native |
|---|---|---:|---:|---:|---:|
| 6700 XT | Min | 19.28 / 19.40 | 18.68 / 18.80 | 24.20 / 24.32 | 20.28 / 20.40 |
| | Inclusive min | 19.60 / 19.72 | 18.68 / 18.80 | 27.08 / 27.20 | 20.32 / 20.44 |
| | Exclusive min | 20.04 / 20.16 | 18.64 / 18.80 | 29.00 / 29.12 | 21.00 / 21.12 |
| | Max | 19.28 / 19.40 | 18.64 / 18.80 | 24.20 / 24.32 | 20.28 / 20.40 |
| | Inclusive max | 19.56 / 19.72 | 18.72 / 18.84 | 27.08 / 27.20 | 20.36 / 20.48 |
| | Exclusive max | 20.04 / 20.16 | 18.68 / 18.80 | 29.04 / 29.16 | 21.00 / 21.08 |
| 610M | Min | 14.00 / 14.56 | 11.32 / 11.92 | 32.20 / 32.76 | 21.76 / 22.32 |
| | Inclusive min | 17.12 / 17.72 | 11.28 / 11.84 | 45.92 / 46.48 | 21.80 / 22.36 |
| | Exclusive min | 18.96 / 19.56 | 11.80 / 12.40 | 53.36 / 53.88 | 24.60 / 25.16 |
| | Max | 14.00 / 14.56 | 11.32 / 11.92 | 32.20 / 32.76 | 21.76 / 22.32 |
| | Inclusive max | 17.12 / 17.72 | 11.28 / 11.84 | 45.92 / 46.48 | 21.80 / 22.40 |
| | Exclusive max | 18.92 / 19.56 | 11.80 / 12.40 | 53.36 / 53.88 | 24.60 / 25.16 |

A second run used four and eight dependent operations, adding the original lane-dependent value between steps instead of `1.0` (which can round away). The shuffle scan selected the unmodified value after the exchange rather than clamping the source lane first. With eight steps, median shuffle versus native times for total / inclusive / exclusive were 31.76 / 39.72–39.76 / 43.44 versus 25.96 / 26.04 / 27.36–27.40 us on the 6700 XT and 60.80 / 94.20 / 109.04 versus 45.84–45.88 / 45.84 / 51.44–51.48 us on the 610M. Ranges span min and max. Both runs together measured 147,456 dispatches; every native paired median was lower.

### Fixed-rate shading on GFX10.3

Both render nodes reported legacy GFX 10.0, but DRM `ip_discovery_version` identified 10.3.2 and 10.3.6. The driver prefers discovery, falling back to the legacy version when absent. It programs `DB_VRS_OVERRIDE_CNTL` (`0x28064`) on pipeline binds, not fast draws. Only GFX10.3 advertises this path. Primitive and attachment rates remain open.

Sapphire assertions pin the two rate bits to their PM4 flags. They cannot prove dynamic state transitions. `tests/test_amd_pm4_safety.sh` walks emitted packets, including a coarse-to-fine rebind without `CLEAR_STATE`; a Defogger trace can check the same register for `0x11`, `0x41`, `0x51` and `0`. `tests/test_vapor_bifrost_amd.sh` verified all 65,536 pixels of an interpolated gradient per rate on each device, switching rates inside a pass for both direct and indirect draws. Coarse blocks must agree exactly, allowing either neighbor at half-integer centers. No GPU faults were detected.

Run `BIFROST_VRS=2x2 bash tests/bench_bifrost.sh /tmp/bifrost-2x2.json` (default `1x1`). The 1,000-draw lit PBR benchmark measured 24 paired rounds using all permutations of the four rates in shuffled order. Values are median / nearest-rank p95 of **run means**, milliseconds per frame, not per-frame percentiles. Each run timed 50/60/60 frames on the 6700 XT and 20/30/30 on the 610M across the three workloads (24,000 frames total). Raw command size was 57,920 bytes at every rate.

| GPU | Workload | 1x1 | 2x1 | 1x2 | 2x2 |
| --- | --- | ---: | ---: | ---: | ---: |
| 6700 XT | 720p sync | 0.4095 / 0.493 | 0.393 / 0.425 | 0.402 / 0.479 | 0.4065 / 0.512 |
| 6700 XT | 720p mailbox | 0.410 / 0.424 | 0.416 / 0.423 | 0.4115 / 0.422 | 0.4175 / 0.428 |
| 6700 XT | 1080p offscreen | 0.326 / 0.368 | 0.314 / 0.317 | 0.3145 / 0.357 | 0.310 / 0.352 |
| 610M | 720p sync | 0.716 / 0.778 | 0.5765 / 0.599 | 0.583 / 0.633 | 0.5045 / 0.528 |
| 610M | 720p mailbox | 0.536 / 0.541 | 0.400 / 0.402 | 0.402 / 0.405 | 0.314 / 0.315 |
| 610M | 1080p offscreen | 1.004 / 1.007 | 0.769 / 0.774 | 0.770 / 0.775 | 0.603 / 0.604 |

At 1080p with three frames in flight, 2x2 beat 1x1 in 22/24 rounds on the 6700 XT and 24/24 on the 610M. A separate 20-round series measured 0.329 vs 0.312 ms and 1.004 vs 0.603 ms respectively. At 720p mailbox on the 6700 XT, 2x2 won only 5/24 rounds. Coarser shading trades detail for fewer fragment invocations; it does not reduce draw count or guarantee faster frames.

### Independent color write masks

`GfxDesc.flags` carries four suppression bits per attachment. The AMD backend intersects format channels with the requested writes in `CB_TARGET_MASK` without changing `CB_SHADER_MASK`, clears or depth. Sapphire checks flag layout; dynamic cache publication after a rejected draw needs a runtime oracle. `tests/test_vapor_bifrost_amd.sh` checked individual channels, all writes disabled, full rebinds, retries after late direct overflow and invalid indirect count alignment, and rejection outside a pass. `tests/test_bifrost_amd_arb_width.sh` checked separate masks on BGRA8, R32U and two RGBA8 targets with D32F, including bit 31 of the native flags, on both power selections. Defogger's draw snapshots expose the target and shader masks for comparison with the offline packet assertions.

Run `BIFROST_COLOR_MASK=rgb BIFROST_VRS=1x1 bash tests/bench_bifrost.sh /tmp/bifrost-rgb.json`. The mask names **enabled** channels. Untimed 720p readback checks every channel against a nonopaque clear; `none` also requires depth coverage. It still binds and clears a color target and is not equivalent to removing the attachment. Both series used all 24 permutations of the four masks in shuffled order at each rate, 1,000 draws per frame, 48,000 timed frames per series across both GPUs and all three workloads. No detected kernel GPU faults. Raw command size stayed at 57,920 bytes.

Final series: median / nearest-rank p95 of 24 run means in ms/frame, three frames in flight.

| GPU | Workload | Rate | RGBA | RGB | Red | No color writes |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6700 XT | 1080p offscreen | 1x1 | 0.3265 / 0.369 | 0.327 / 0.369 | 0.326 / 0.370 | 0.309 / 0.352 |
| 6700 XT | 1080p offscreen | 2x2 | 0.310 / 0.348 | 0.3105 / 0.352 | 0.309 / 0.354 | 0.309 / 0.352 |
| 610M | 1080p offscreen | 1x1 | 1.004 / 1.005 | 1.004 / 1.006 | 1.004 / 1.004 | 0.3735 / 0.376 |
| 610M | 1080p offscreen | 2x2 | 0.603 / 0.604 | 0.603 / 0.606 | 0.603 / 0.603 | 0.374 / 0.378 |
| 6700 XT | 720p mailbox | 1x1 | 0.418 / 0.435 | 1.049 / 1.089 | 1.0405 / 1.092 | 0.312 / 0.360 |
| 6700 XT | 720p mailbox | 2x2 | 0.417 / 0.439 | 1.052 / 1.088 | 1.0405 / 1.091 | 0.3135 / 0.372 |
| 610M | 720p mailbox | 1x1 | 0.536 / 0.540 | 0.5365 / 0.541 | 0.536 / 0.541 | 0.176 / 0.180 |
| 610M | 720p mailbox | 2x2 | 0.314 / 0.317 | 0.314 / 0.318 | 0.314 / 0.318 | 0.176 / 0.220 |

Partial masks did not improve offscreen throughput. On the 6700 XT mailbox path, RGB and red-only writes were slower than RGBA in every paired round in both series. Synchronous 720p device-memory medians at 1x1 were 0.3995 / 0.4095 / 0.4105 / 0.398 ms respectively, so the mailbox penalty did not generalize to all 720p targets. Use masks for preservation, not as a bandwidth shortcut.

## Independent blending on four targets

`tests/test_bifrost_amd_arb_width.sh` verified exact RGBA8 pixels through mixed → opaque → mixed pipeline switches on both devices. `GfxDesc.flags` bits 24–29 select MRT1–3 without enlarging the pipeline or adding PM4 packets. Sapphire asserts the preset table order. The actual descriptor is dynamic: `tests/test_vapor_bifrost_amd.sh` checks invalid presets, absent slots and integer targets before shader allocation. Defogger can inspect the emitted `CB_BLENDn_CONTROL` and `SX_MRTn_BLEND_OPT` writes, not recover rejected descriptors from a command stream.

Run `bash tests/bench_bifrost_amd_mrt.sh --run --power low --memory readback --warmup 15 --iterations 100 --rounds 24` and repeat with `high` and `mapped-gpu` (`GPU | UPLOAD`). Each batch records, clears, draws one full-screen triangle and waits for each frame, including PM4 validation. One 850×1050 BGRA8 primary stays opaque; three RGBA8 secondaries use opaque, mixed (alpha, premultiplied, additive), or all additive. D32F is enabled. Readback checks all channels at the origin, center and last pixel after timing. All six orders ran four times per configuration, 28,800 timed frames total. Values are median / nearest-rank p95 of **batch means**, ms/frame, not GPU-only timings or individual frame tails.

| GPU | Color memory request | Opaque | Mixed | Additive |
| --- | --- | ---: | ---: | ---: |
| 6700 XT | Readback | 1.554 / 1.607 | 1.741 / 1.792 | 1.745 / 1.794 |
| 6700 XT | Mapped GPU | 0.470 / 0.476 | 0.524 / 0.549 | 0.523 / 0.551 |
| 610M | Readback | 1.475 / 1.480 | 3.150 / 3.163 | 3.152 / 3.171 |
| 610M | Mapped GPU | 1.476 / 1.480 | 3.317 / 3.324 | 3.319 / 3.327 |

The 6700 XT took about one third as long with mapped GPU targets as with readback targets. The 610M did not benefit from that change. On both, mixed and additive medians were within 1% of each other. These results do not isolate the cost of individual blend equations.

### Per-target blend equations

`tests/bench_bifrost_amd_mrt.sh --equations --run --warmup 15 --iterations 100 --rounds 20` uses the same geometry, depth and memory paths, with overlapping source and destination channels. MRT0 stays opaque. MRT1–3 all apply the selected operation to RGBA with unit factors. Two balanced ten-round cycles per device and memory path gave 40,000 timed frames. Median / p95 of batch means in ms/frame, including CPU recording and fence waits:

| GPU | Color memory | Add | Min | Max | Source − destination | Destination − source |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 6700 XT | Readback | 1.654 / 1.706 | 1.661 / 1.698 | 1.660 / 1.706 | 1.662 / 1.698 | 1.669 / 1.712 |
| 6700 XT | Mapped GPU | 0.488 / 0.492 | 0.487 / 0.490 | 0.487 / 0.491 | 0.488 / 0.490 | 0.488 / 0.491 |
| 610M | Readback | 3.149 / 3.179 | 3.149 / 3.183 | 3.149 / 3.183 | 3.151 / 3.178 | 3.151 / 3.177 |
| 610M | Mapped GPU | 3.343 / 3.411 | 3.334 / 3.422 | 3.339 / 3.379 | 3.337 / 3.405 | 3.340 / 3.377 |

Median paired batch ratios versus addition ranged from 0.997 to 1.003. Memory placement mattered more than equation choice here. The timed variants check exact pixels after each batch. The separate arbitrary-width fixture exercises different equations simultaneously and switches back to opaque. VAPOR rejects even zero-code MIN on absent and integer slots.

### Custom blend factors, separate alpha and logic operations

`tests/bench_bifrost_amd_mrt.sh --color-ops --run --warmup 6 --iterations 32 --rounds 20` benchmarks all 16 logic operations plus opaque, preset additive, equivalent custom additive and split RGB/alpha. Repeat for `--power low|high` and `--memory mapped-gpu|readback`. All four targets participate, unlike the secondary-only equation series. Split multiplies source RGB by destination alpha and computes destination minus source alpha. A balanced order places each variant in each position once. Across 51,200 timed frames, each batch verified exact BGRA8 and RGBA8 readbacks at three locations. Selected median / p95 batch means (ms/frame, recording through wait):

| GPU | Memory | Opaque | Preset add | Custom add | Split | XOR | Keep destination |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 6700 XT | Mapped GPU | 0.449 / 0.452 | 0.506 / 0.512 | 0.506 / 0.510 | 0.505 / 0.559 | 0.512 / 0.517 | 0.316 / 0.344 |
| 6700 XT | Readback | 1.461 / 1.497 | 1.655 / 1.728 | 1.650 / 1.739 | 1.669 / 1.721 | 1.672 / 1.711 | 0.750 / 0.803 |
| 610M | Mapped GPU | 1.476 / 1.479 | 3.464 / 3.474 | 3.463 / 3.473 | 3.464 / 3.477 | 3.595 / 3.601 | 0.437 / 0.441 |
| 610M | Readback | 1.477 / 1.481 | 3.428 / 3.501 | 3.421 / 3.473 | 3.424 / 3.454 | 3.488 / 3.523 | 0.438 / 0.443 |

Custom additive medians were within 0.3% of the preset on this full-screen workload. These are not pipeline-switch timings: a custom primary adds two register writes on bind, general logic adds one. The public descriptor remains 192 bytes; the internal AMD pipeline now takes 144 rather than 136 bytes. COPY uses opaque state. NO_OP suppresses color writes without skipping depth or clears. In separate eight-round mapped-GPU runs (10 warmups, 60 timed frames per batch), replacing native destination-copy ROP3 with write suppression reduced the 610M median from 3.583 to 0.439 ms. The 6700 XT changed from 0.713 to 0.323 ms, but its opaque control also moved from 0.614 to 0.469 ms, so the runs do not isolate the entire difference.

On both boards a generated sweep of `tests/test_bifrost_amd_arb_width.sh` checked all 121 source/destination factor pairs for ADD against a scalar RGBA8 model (maximum error one channel unit). `tests/test_std_bifrost_live.sh` checks asymmetric R8 logic and unclamped RGBA32F subtraction with separate alpha MAX. Sapphire asserts field alignment; VAPOR rejects malformed words and incompatible targets. The live switch fixture verifies the push cursor does not advance on a rejected color-format bind. Defogger can inspect CB, SX and ROP3 writes, but a rejected draw leaves no packet to inspect.

Follow-up verification: exercise translucent MRT picking without a pipeline cache in `std/bifrost/scene.hydro` and clarify whether depth attachment compatibility is pass- or pipeline-owned in `std/bifrost/drivers/amd.asm`. Use VAPOR to compare cached and uncached draws, and inspect `DB_DEPTH_CONTROL` in Defogger; static layout checks cannot resolve dynamic attachment choices.

Separate lifecycle follow-up in `std/bifrost/drivers/amd.asm`: pipeline slots and shader storage use monotonic allocation. Exercise repeated create/free and late allocation failures with VAPOR before introducing reuse; Sapphire's layout checks cannot prove runtime reclamation, and Defogger would need host allocation traces rather than PM4 alone.

### Independent custom blends and constant factors

`CAP_SLOT_BLEND` keeps the 192-byte `GfxDesc` ABI and adds an opt-in 224-byte `GfxBlendDesc`. AMD pipeline storage rises from 144 to 192 bytes per reserved slot. Only binds using constant factors after MIN/MAX normalization need a six-dword `SET_CONTEXT_REG` packet. The live switch fixture checks that byte delta, ignored words, and exact colors after changing and restoring constants. VAPOR checks invalid descriptors and single-target direct and indirect draws. A generated ADD sweep on each GPU compared all 225 factor pairs against scalar RGBA8 results; the largest discrepancy was one channel unit.

`tests/bench_bifrost_amd_mrt.sh --slot-blend --run --warmup 8 --iterations 48 --rounds 20`, with both power and memory choices, measured 15,360 frames per series. Each batch checked three pixels on each of four targets. Median / p95 batch means (ms/frame, 850x1050 plus D32F, recording through fence wait), second series:

| GPU | Memory | Shared add | Per-slot add | Mixed | Constant factors |
|---|---|---:|---:|---:|---:|
| 6700 XT | Readback | 1.666 / 1.690 | 1.666 / 1.691 | 1.663 / 1.689 | 1.632 / 1.658 |
| 6700 XT | Mapped GPU | 0.476 / 0.501 | 0.474 / 0.503 | 0.477 / 0.500 | 0.483 / 0.498 |
| 610M | Readback | 3.307 / 3.318 | 3.304 / 3.315 | 3.307 / 3.317 | 3.140 / 3.154 |
| 610M | Mapped GPU | 3.459 / 3.503 | 3.458 / 3.491 | 3.457 / 3.518 | 3.231 / 3.252 |

Across both series, median paired per-slot/shared additive ratios ranged from 0.999 to 1.005. The constant workload uses different equations, including source-only and destination-only results; it does not isolate the cost of writing constants. The two series reversed device and memory order and used equivalent MIN/MAX factors.

Verification follow-up: `std/gpu/amd/pm4_verify.asm` bounds-checks context writes but does not shadow blend state. Generate the four `CB_BLEND_*` addresses and assert their spacing in Sapphire, then use mutated VAPOR packets and Defogger register traces to check missing constants and mismatched CB/SX state. Static layout alone cannot prove a dynamic bind sequence.

## Raster modes on GFX10.3

`CAP_RASTER_MODES` adds line strips, triangle fans, wireframe, programmable line width and depth clamp. Both the public descriptor and the AMD pipeline stay at 192 bytes. The driver precomputes the polygon setup word at pipeline creation. Lines and wireframes explicitly program `PA_SU_LINE_CNTL` (one three-dword packet); relying on reset state produced clear pixels instead of edges. Depth clamp adds one three-dword clip-control override. The base bind restores clipping, fill and triangle-list state.

`tests/bench_bifrost_amd_mrt.sh --raster --run --rounds 20 --warmup 12 --iterations 64` ran with both `--power low|high` and `--memory readback|mapped-gpu`. The second series used mapped GPU targets and `--instances 8 --warmup 4 --iterations 16`, also for 20 rounds. Each series balanced order over ten variants. Total: 51,200 + 6,400 measured frames. Each frame records, clears four 850x1050 color targets and D32F, draws once, submits and waits. D32F EQUAL against the expected depth checks both clamp endpoints and lets overlapping instances shade the same pixels. The fills cover a quad; the outlines draw the same three edges. Do not compare fills to outlines as equivalent work.

Median batch means in microseconds per frame:

| GPU | Memory | Instances | Triangles | Fan | Strip | Clamp near / far | Line list | Line strip | Wireframe | 7px strip / wireframe |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 6700 XT | Readback | 1 | 1447 | 1446 | 1451 | 1455 / 1446 | 752 | 755 | 753 | 758 / 763 |
| 6700 XT | Mapped GPU | 1 | 430 | 422 | 430 | 415 / 430 | 296 | 296 | 295 | 297 / 297 |
| 610M | Readback | 1 | 1475 | 1475 | 1476 | 1475 / 1476 | 353 | 352 | 351 | 356 / 356 |
| 610M | Mapped GPU | 1 | 1475 | 1474 | 1474 | 1474 / 1475 | 351 | 352 | 351 | 355 / 355 |
| 6700 XT | Mapped GPU | 8 | 1221 | 1220 | 1220 | 1220 / 1221 | 281 | 281 | 281 | 294 / 294 |
| 610M | Mapped GPU | 8 | 9440 | 9437 | 9433 | 9437 / 9437 | 428 | 428 | 428 | 472 / 472 |

Median paired fan/list and clamp/list time ratios were 0.995 to 1.005. At eight instances seven-pixel edges cost 4.1-4.4% more on the 6700 XT and 10.3% more on the 610M than the corresponding one-pixel edges. Eight-instance wireframe batch p95 rose from 359 to 374 us and 432 to 479 us respectively. These are whole-frame measurements, not isolated raster throughput. Fixed clear and submission costs matter especially for a single outline; the discrete GPU's batch times also varied between series.

`tests/test_bifrost_amd_arb_width.sh` checks three-pixel strip to fan to one-pixel clamped wireframe to solid switches. `tests/test_vapor_bifrost_amd.sh` checks clipping restoration on direct and indirect draws and rejects non-increasing timestamps. `tests/test_bifrost_ergo.sh` exercises previously colliding cache keys. Sapphire checks sizes and registers but cannot prove dynamic key uniqueness or reset-state coverage. VAPOR can vary state order and compare pixels; Defogger can check the line-width, primitive, clip and polygon writes at each draw. A cache hit with the wrong requested descriptor also needs a host-side trace.

## Sampler controls on GFX10.3

`tests/test_bifrost_mip_live.sh` checks both installed GPUs against mip colors, not just one another. The two axes are probed inside and outside the image, including alpha for transparent versus opaque black. The 1.5 and 3.5 level limits produced the expected half blends, explicit [0,0] selected red level zero, and biases of +/-1.5 changed a level-two sample to levels 3.5 and 0.5. These controls use the existing 16-byte binding and 48-byte native slot, with no shader instructions or additional packets.

Sapphire checks register and stack contracts, not runtime sampler words. `tests/test_vapor_bifrost_amd.sh` exhausts the 128 axis/border encodings, checks capability rejection, and verifies that a malformed second sampler leaves both slots untouched. Defogger can inspect the S# words at offsets 32..47 and watch the destination for writes on rejection; descriptor bytes alone cannot establish the sampled LOD.

**Host cost:** `bash tests/bench_bifrost_ergo.sh` measures Ergo conversion and native table packing in 256-slot batches, not GPU execution. Five runs of 32 samples per mode, 16,384 bindings per sample, gave median-of-run-medians of 170.60 us (10.41 ns/binding) for trilinear 4x anisotropy and 182.49 us (11.14 ns/binding) with split addressing, white border, LOD range and bias. Tables can be reused across draws.

**GPU workload:** `bash tests/bench_bifrost_amd_sampler.sh --run --power low --memory mapped-gpu --instances 1 --warmup 12 --iterations 32 --rounds 20` (repeat with `high` and with 4 instances). Ten variants in balanced order, 25,600 timed frames total. Each batch checks four exact pixels and zero remaining resources. A 1024x1024 BGRA8 quad samples a 512x512 RGBA8 mip chain with UV span 8, giving LOD 2. Times below are median batch means in microseconds per frame, including recording, clear, draw, host barrier, submission and fence wait. They are not shader-only times.

| GPU | Instances | Repeat | Split U/V | White border | Clamp [3,4] | Bias +2 | Bias -2 | Clamp [0,0] |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 6700 XT | 1 | 1404 | 1378 | 1385 | 1393 | 1407 | 1379 | 1406 |
| 6700 XT | 4 | 1096 | 1089 | 1095 | 1090 | 1085 | 1093 | 1094 |
| 610M | 1 | 372 | 372 | 372 | 372 | 374 | 720 | 719 |
| 610M | 4 | 1087 | 1089 | 1089 | 1087 | 1089 | 2488 | 2491 |

The 610M slowdown follows **which mip is fetched**: bias -2 and zero bias clamped to level zero both cost 1.93-1.94x at one instance and 2.29x at four versus repeat at mip 2. Level zero spans 1 MiB instead of 64 KiB; no cache counters were collected. Other 610M variants stayed within 0.5% by median paired ratio. All 6700 XT variants stayed within 1.1% by that measure, but the one-instance series was slower than the four-instance series. Compare only against the matched baseline within each series, not across loads or devices.

## Texture gather and explicit LOD zero on GFX10.3

Classic `amd_rdna2` lowers `gather2d`, `gather2d_lz` and `sample2d_lz` to one MIMG instruction each after the same descriptor loads and coordinate moves as `sample2d`. A single dmask bit selects the gather channel. No descriptor changes. The V2 bindless path rejects these classic table operations before allocation; it does not support overlapping texture tuples.

`tests/test_gpu_shader_ir_v2.sh` checks slot 15, all channels, operand rejection, register bounds and instruction words. Review found a missed PARAM export when a vertex tuple crossed a varying boundary. Contracts check register use, not the dynamic export count; the offline test now checks PARAM1 for v10..v13. Defogger can inspect MIMG dmask, VM waits and PARAM exports. A VAPOR differential oracle can vary UVs and compare each gather against four point samples; the live benchmark checks exact channel and corner order with texel parity, border reads, aliased coordinates and both mip levels on both devices.

`bash tests/bench_bifrost_amd_sampler.sh --gather --run --memory mapped-gpu --power low --instances 4 --warmup 10 --iterations 32 --rounds 14` (also high, one instance, and a repeat at four instances). 14 variants in balanced order, 37,632 timed frames. Median microseconds per 1024x1024 frame, including recording, clear, validation, draw, submission and fence wait. Speedup is the median paired ratio, not the ratio of medians. The baseline uses four LOD-zero point samples at half-texel offsets and assembles the red components in gather order.

| GPU | Instances | Four points | Gather LZ | Speedup | Faster rounds |
|---|---:|---:|---:|---:|---:|
| RX 6700 XT | 1 | 1383.9 | 1366.6 | 1.03x | 10/14 |
| RX 6700 XT | 4 | 1355.5 | 1236.3 | 1.11x | 14/14 |
| RX 6700 XT | 4 repeat | 1244.1 | 1100.3 | 1.14x | 13/14 |
| Radeon 610M | 1 | 1249.4 | 719.9 | 1.74x | 14/14 |
| Radeon 610M | 4 | 4603.4 | 2488.3 | 1.85x | 14/14 |
| Radeon 610M | 4 repeat | 4605.2 | 2486.8 | 1.85x | 14/14 |

The discrete GPU's single-instance results were noisy. On the 610M, four-instance batch p95 was 2505 versus 4618 us in the first series. Explicit `sample2d_lz` stayed within 0.5% of implicit sampling clamped to mip zero by paired median in all six series. These are whole-frame comparisons, not isolated sampler throughput.

## Hardware comparison sampling and gather on GFX10.3

Classic `sample2d_c`, `gather2d_c` and their `_lz` forms each issue one MIMG with reference, U and V coordinates. The sampler selects one of eight comparisons. `tests/test_bifrost_250_bcn_premipped.sh` checks descriptor words and rejection without the capability. `tests/test_gpu_shader_ir_v2.sh` checks scratch sizing, reference-only VM dependencies, target rejection and encodings. Sapphire checks cannot prove which comparison a runtime descriptor contains. Defogger can inspect S# word 0 bits 14:12 and the MIMG instruction; a VAPOR differential check needs texel values and the reference as well.

`bash tests/bench_bifrost_amd_sampler.sh --compare --run --memory mapped-gpu --power high --instances 4 --warmup 8 --iterations 24 --rounds 16` (also low and one instance). 24,576 timed frames, 16 variants in balanced order, 1024x1024 BGRA8 output, 512x512 R32F input. Each batch checked four pixels. Probes covered all eight comparisons, implicit versus explicit LOD, aliasing and a dependent reference. At mip zero each pixel lies on a four-texel intersection; averaging four comparison taps or a comparison gather gives the same 0.75 as hardware linear filtering (191 UNORM8). This measures whole frames including recording, clear, PM4 validation and fence wait, not arbitrary shadow-map workloads or depth attachment transitions.

| GPU | Instances | Four taps + mean | Gather + mean | Hardware PCF | PCF batch p95 | Paired speedup vs taps |
|---|---:|---:|---:|---:|---:|---:|
| RX 6700 XT | 1 | 1027 us | 903 us | 903 us | 908 us | 1.14x |
| RX 6700 XT | 4 | 1559 us | 1266 us | 1267 us | 1283 us | 1.23x |
| Radeon 610M | 1 | 1253 us | 718 us | 717 us | 722 us | 1.75x |
| Radeon 610M | 4 | 4626 us | 2479 us | 2480 us | 2498 us | 1.86x |

Times are medians except p95. Hardware PCF and gather plus averaging differed by less than 0.2% in median frame time. The fixed weights here favor a simple gather average; a general bilinear implementation must also compute fractional weights.

## Bindless gather and comparison on GFX10.3

`SH_OP_GATHER_BINDLESS_2D` (130), `SH_OP_SAMPLE_C_BINDLESS_2D` (131) and `SH_OP_GATHER_C_BINDLESS_2D` (132) lower in `std/gpu/amd/rdna_v2.asm` to single `image_gather4_lz`, `image_sample_c_lz` and `image_gather4_c_lz` MIMG instructions with full `SH_FLG_NONUNIFORM` dual-descriptor waterfall support and non-overlapping spill scratch (`v244..v253`).

`bash tests/test_amd_bindless_gather_cmp.sh --run --all-gpus` verified bit-exact readback across 32,768 lanes (uniform and NONUNIFORM waterfall across all 4 RGBA channels, hardware PCF and shadow gather) on both RDNA 2 GPUs with 31 paired dispatches (median submit-to-fence):

| GPU | Gather | 4x sample | PCF | 4x point shadow |
|---|---:|---:|---:|---:|
| RX 6700 XT | 92.25 us | 94.57 us | 133.41 us | 135.23 us |
| Radeon 610M | 46.00 us | 67.13 us | 45.20 us | 67.03 us |

## Eight MRT slots and dual-source blending on GFX10.3

- **8 MRTs (`CAP_MRT8`)**: opt-in `PassMrt8` (304 B, `PASS_FLAG_MRT8`) and `GfxMrt8Desc` (264 B) extend AMD RDNA 2 rendering to all 8 hardware CB slots (`CB_COLOR0..7`, `CB_BLEND0..7_CONTROL`, `SX_MRT0..7_BLEND_OPT`, 32-bit `SPI_SHADER_COL_FORMAT`/`CB_SHADER_MASK`/`CB_TARGET_MASK`), with `mrt 0..7` supported in `src/shader.asm`, `std/gpu/shader_ir.asm`, and `std/gpu/amd/rdna.asm`. Legacy `Pass` (176 B) and `GfxDesc` (192 B) ABIs are unchanged.
- **Dual-source blending (`CAP_DUAL_SOURCE_BLEND`)**: `FACTOR_SRC1_COLOR` (15), `FACTOR_ONE_MINUS_SRC1_COLOR` (16), `FACTOR_SRC1_ALPHA` (17), and `FACTOR_ONE_MINUS_SRC1_ALPHA` (18) route MRT0 + MRT1 exports into CB0 with `CB_COLOR_CONTROL.DISABLE_DUAL_QUAD`, `SX_PS_DOWNCONVERT = 0`, `CB_COLOR1_INFO = 0`, and `CB_TARGET_MASK` / `CB_SHADER_MASK` dual-export gating.

`bash tests/test_amd_mrt8_dual_src.sh --run --all-gpus` passed bit-exact 8-MRT readbacks (independent per-slot blends and write masks) and dual-source blend verification (Modes 1 & 2 + mid-pass opaque switch) on both GPUs (256x256, 5 paired rounds x 100 frames):

| GPU | 4-MRT opaque | 8-MRT opaque | Std alpha | Dual-source |
|---|---:|---:|---:|---:|
| RX 6700 XT | 63.14 us | 118.12 us (1.90x) | 40.09 us | 40.41 us (1.03x) |
| Radeon 610M | 126.02 us | 272.02 us (2.15x) | 57.73 us | 68.95 us (1.18x) |

## Wave64 compute and subgroups on GFX10.3

- `COMPUTE_FLAG_WAVE64` (`1`) and `CAP_WAVE64` (`1 << 28`) enable native RDNA 2 Wave64 compute dispatch (`COMPUTE_DISPATCH_INITIATOR.CS_W32_EN = 0`, 4-VGPR granularity in `COMPUTE_PGM_RSRC1.VGPRS`) across direct and indirect dispatch (`std/gpu/amd/compute.asm`, `std/bifrost/drivers/amd.asm`).
- `rdna.lower_wave64` (`RDNA_GEN_FLG_WAVE64` / `RDNA_OUT_FLG_WAVE64`) lowers 64-bit EXEC control flow (`s_and_saveexec_b64`, `s_andn2_b64`, `s_or_b64`, `s_mov_b64`), 64-bit `ATOMIC_ADD_F32` CAS loops, `subgroup_count` (`s_bcnt1_i32_b64`), `subgroup_exclusive_count` (`v_mbcnt_lo` + `v_mbcnt_hi`), `subgroup_broadcast_first`, `subgroup_ballot`, and full 64-lane cross-half-wave `subgroup_shuffle` via a zero-LDS `v_readfirstlane_b32` + `v_readlane_b32` waterfall (since GFX10.3 `ds_bpermute_b32` is 32-lane per half-wave in Wave64).

`bash tests/test_amd_wave64.sh --run --all-gpus` passed 64x64 lanes (5 bit-exact results/lane) on both GPUs (65,536-element benchmark, 31 paired rounds, median submit-to-fence):

| GPU | Wave32 | Wave64 | Paired speedup |
|---|---:|---:|---:|
| RX 6700 XT | 64.54 us | 64.66 us | 1.00x |
| Radeon 610M | 32.80 us | 24.31 us | 1.25x |

## Storage images on GFX10.3

- `SH_OP_IMAGE2D_LOAD` (133), `SH_OP_IMAGE2D_STORE` (134) and `SH_OP_IMAGE2D_ATOMIC_ADD` (135) lower in `std/gpu/amd/rdna.asm` to single `image_load`, `image_store`, and `image_atomic_add` (`unorm`, `glc`) MIMG instructions using T#-only descriptor loads (no S# sampler), with full Sapphire shader syntax (`image2d_load`, `image2d_store`, `image2d_atomic_add`) in `src/shader.asm`.
- `USAGE_STORAGE` (`16`) and `CAP_STORAGE_IMAGE` (`1 << 29`) are advertised on AMD RDNA 2 across linear non-sRGB formats (`RGBA8`, `BGRA8`, `RGBA16F`, `RGBA32F`, `R32F`, `R32U`, `RG16F`, `R8`, `RGBA8_SNORM`, `RGB10A2`, `R11G11B10F`).

`bash tests/test_amd_storage_image.sh --run --all-gpus` passed bit-exact readback across 4,096 pixels per format (RGBA8, RGBA32F, R32U) and 65,536 concurrent atomic returns on both GPUs (256x256 RGBA8, 31 paired rounds, median submit-to-fence):

| GPU | Image load+store | Raw buffer copy |
|---|---:|---:|
| RX 6700 XT | 79.21 us | 76.36 us |
| Radeon 610M | 40.04 us | 34.47 us |

## Hardware stencil operations on GFX10.3

- `Format.D32F_S8`, `USAGE_STENCIL` (`32`), `CAP_STENCIL` (`1 << 30`), `StencilFace`, `GfxStencilDesc` (opt-in, preserving `GfxDesc` = 192 B and `Pass` = 176 B), and `PASS_FLAG_CLEAR_STENCIL` implement full RDNA 2 dual-plane Z32F + S8 depth/stencil attachments (`DB_STENCIL_INFO`, `DB_STENCIL_READ/WRITE_BASE`, `DB_STENCIL_CONTROL`, `DB_STENCILREFMASK`, `DB_STENCILREFMASK_BF`, `DB_DEPTH_CONTROL`, and PM4 verification in `std/gpu/amd/pm4_verify.asm`).
- `bash tests/test_amd_stencil.sh --run --all-gpus` passed bit-exact replace, equal/not-equal, increment-clamp, two-sided front/back stencil, nonzero clear, and mid-pass stencil-disable checks with PM4 validation enabled on both GPUs (256x256, 31 paired rounds):

| GPU | Stencil-masked | Unmasked | Paired ratio |
|---|---:|---:|---:|
| RX 6700 XT | 92.39 us | 99.87 us | 0.93x |
| Radeon 610M | 44.44 us | 45.87 us | 0.95x |

## Dedicated SDMA v5.2 ring transfers on GFX10.3

- `std/gpu/amd/sdma.asm` (Layer-1 freestanding, 6-ABI contract-proven) emits SDMA v5.2 packets (`SDMA_OP_NOP`, chunked `COPY_LINEAR`, chunked `CONST_FILL`, 2D pitched `COPY_LINEAR_SUB_WINDOW`, `GET_GLOBAL_TIMESTAMP`, 8-dword `pad_end`), submitted natively via `drm.AMDGPU_HW_IP_DMA` in `std/gpu/drm/amdgpu_rt.asm` and `std/gpu/backend/amd_drm.asm` across all available rings (rings 0 and 1 on RX 6700 XT, ring 0 on Radeon 610M).
- `bash tests/test_amd_sdma.sh --run --all-gpus` passed bit-exact fills (4 KiB, 4 MiB), linear copies (64 B..8 MiB), 2D pitched sub-window copies, ring 1 submission on 6700 XT, hardware timestamps, and zero kernel GPU faults (8 MiB, 21 paired rounds):

| GPU | SDMA copy | CP-DMA copy | SDMA fill | CP-DMA fill |
|---|---:|---:|---:|---:|
| RX 6700 XT | 185.86 us (45.1 GB/s) | 176.27 us (47.6 GB/s) | 182.60 us (45.9 GB/s) | 178.90 us (46.9 GB/s) |
| Radeon 610M | 226.06 us (37.1 GB/s) | 227.30 us (36.9 GB/s) | 159.13 us (52.7 GB/s) | 158.62 us (52.9 GB/s) |

## DCC and HTILE hardware compression on GFX10.3

- `std/gpu/amd/compress.asm` (Layer-1 freestanding, 6-ABI contract-proven) implements HTILE depth compression/fast-clear (`DB_HTILE_DATA_BASE`, `DB_HTILE_SURFACE`, `DB_Z_INFO.TILE_SURFACE_ENABLE`, `HTILE_FAST_CLEAR_Z1 = 0xfffff300`) and DCC color compression/fast-clear/hardware decompress (`CB_COLOR0_DCC_BASE/CONTROL`, `SW_64KB_S`, `CB_DCC_DECOMPRESS`).
- `bash tests/test_amd_compression.sh --run --all-gpus` passed bit-exact verification against poisoned Z32F (`0.0f`) and poisoned `SW_64KB_S` color (`0xdeadbeef`) on both GPUs (512x512, 31 paired rounds):

| GPU | HTILE | Raw Z32F | HTILE speedup | DCC | Linear | DCC speedup |
|---|---:|---:|---:|---:|---:|---:|
| RX 6700 XT | 99.9 us | 251.0 us | 2.52x | 58.1 us | 142.0 us | 2.80x |
| Radeon 610M | 100.5 us | 238.2 us | 2.37x | 158.0 us | 530.9 us | 3.36x |

## Hardware MSAA (2x/4x/8x) and CB resolve on GFX10.3

- `std/gpu/amd/msaa.asm` (Layer-1 freestanding, 6-ABI contract-proven) programs `PA_SC_AA_CONFIG`, `PA_SC_AA_SAMPLE_LOCS_PIXEL_*`, `DB_EQAA`, `PA_SC_MODE_CNTL_0`, tiled `SW_64KB_S` MSAA `CB_COLOR0_ATTRIB`, and hardware `CB_RESOLVE` (mode 3) with GPU detiling to linear RGBA8.
- `bash tests/test_amd_msaa.sh --run --all-gpus` verified exact interior, exterior, and intermediate anti-aliased edge coverage levels (2x: `128`; 4x: `64, 128, 191`; 8x: `32, 64, 96, 128, 159, 191, 223`) with zero GPU faults on both GPUs (256x256, 21 paired rounds):

| GPU | 1x | 2x | 4x | 8x |
|---|---:|---:|---:|---:|
| RX 6700 XT | 69.16 us | 101.09 us | 123.08 us | 160.33 us |
| Radeon 610M | 47.53 us | 81.51 us | 121.83 us | 202.36 us |

## Hardware ray tracing (`image_bvh64_intersect_ray` + BVH4) on GFX10.3

- `std/gpu/amd/rt.asm` (Layer-1 freestanding, 6-ABI contract-proven) implements RDNA 2 BVH4 128-byte `box32` and 64-byte `tri0` node builders, BVH buffer descriptors, and the native `image_bvh64_intersect_ray` MIMG instruction encoder (verified against `llvm-mc -mcpu=gfx1031`).
- `bash tests/test_amd_rt_bvh.sh --run --all-gpus` verified 100% exact hit/miss and triangle indices (`0` max distance error, `3.31e-8` max barycentric error vs CPU Möller-Trumbore) across 4,096 + 65,536 rays on both GPUs (21 paired rounds):

| GPU | Hardware RT | Software RT | Speedup |
|---|---:|---:|---:|
| RX 6700 XT | 120.25 us | 126.11 us | 1.05x |
| Radeon 610M | 67.06 us | 70.66 us | 1.05x |

## Primitive and attachment VRS on GFX10.3

- `std/gpu/amd/vrs.asm` (Layer-1 freestanding, 6-ABI contract-proven) implements per-primitive VRS (`PA_CL_VS_OUT_CNTL.USE_VTX_VRS_RATE`, `SPI_SHADER_POS_FORMAT` POS1, `exp pos1` `.y` bits `[3:2]`/`[5:4]`), HTILE image-based attachment VRS (`DB_HTILE_SURFACE.VRS_HTILE_ENCODING = 2`, HTILE bits `[7:6]`/`[11:10]`), and `PA_CL_VRS_CNTL` / `DB_VRS_OVERRIDE_CNTL` hardware combiners (`PASSTHRU`, `OVERRIDE`, `MIN`, `MAX`, `SATURATE`).
- `bash tests/test_amd_vrs_advanced.sh --run --all-gpus` passed bit-exact per-primitive, HTILE attachment, and `MAX`/`MIN` combiner verification with zero GPU faults on both GPUs (512x512, 21 paired rounds):

| GPU | Per-Prim 1x1 | Per-Prim 2x2 | HTILE 1x1 | HTILE 2x2 | Speedup |
|---|---:|---:|---:|---:|---:|
| RX 6700 XT | 324.2 us | 158.7 us | 325.9 us | 158.7 us | 2.05x |
| Radeon 610M | 6079.2 us | 1541.8 us | 6079.4 us | 1542.6 us | 3.94x |

## Hardware mesh shaders (NGG pipeline) on GFX10.3

- `std/gpu/amd/mesh.asm` (Layer-1 freestanding, 6-ABI contract-proven) implements the RDNA 2 NGG mesh shader pipeline (`SPI_SHADER_PGM_*_GS`, `VGT_SHADER_STAGES_EN`, `GE_CNTL`, `GE_MAX_OUTPUT_PER_SUBGROUP`, `GE_NGG_SUBGRP_CNTL`, `VGT_GS_ONCHIP_CNTL`), meshlet dispatch, and ISA encoders (`s_sendmsg(MSG_GS_ALLOC_REQ)` = `0xbf900009`, `exp prim`, `exp pos0`, `exp param0`).
- `bash tests/test_amd_mesh.sh --run --all-gpus` passed bit-exact zero-VB procedural quad and 128-triangle meshlet grid readbacks with zero GPU faults on both GPUs (256x256, 21 paired rounds):

| GPU | NGG mesh | Legacy VS+IB |
|---|---:|---:|
| RX 6700 XT | 61.77 us | 61.43 us |
| Radeon 610M | 33.62 us | 33.27 us |

## VCN 3.0 hardware video decode and encode on GFX10.3

- `std/gpu/amd/vcn.asm` (Layer-1 freestanding, 6-ABI contract-proven), `std/abi/drm.asm` (`AMDGPU_HW_IP_VCN_DEC = 6`, `AMDGPU_HW_IP_VCN_ENC = 7`, `AMDGPU_HW_IP_VCN_JPEG = 8`), `std/gpu/drm/amdgpu_rt.asm`, and `std/gpu/backend/amd_drm.asm` implement native VCN 3.0 H.264 encode and decode ring submission and firmware feedback verification.
- `bash tests/test_amd_vcn.sh --run --all-gpus` ran full hardware H.264 IDR encode -> hardware H.264 decode -> byte-exact 6,144-byte NV12 match against FFmpeg on both GPUs with zero GPU faults:

| Submit-to-fence latency (us) | RX 6700 XT | Radeon 610M |
|---|---:|---:|
| Encode initialize | 3429.6 | 1660.6 |
| Encode frame (64x64 H.264 IDR) | 885.6 | 1375.6 |
| Encode close | 179.0 | 1723.5 |
| Decode create | 3521.7 | 792.3 |
| Decode frame (64x64 NV12) | 1196.2 | 499.3 |
| Decode destroy | 214.2 | 108.3 |

## Reproducing the evidence

- `lspci -nnk`, `ls -l /dev/dri/by-path`, `rocminfo`; read `mem_info_{vram,vis_vram,gtt}_total` and `ip_discovery/die/0/{GC,SDMA*,UVD,DMU}/*/{major,minor,revision}` under each `/sys/class/drm/cardN/device`. Check connector `status` separately.
- Query `amdgpu_query_hw_ip_info` on each render node for GFX, COMPUTE, DMA, VCN_DEC, VCN_ENC and VCN_JPEG, instance 0; compare `available_rings`, not IP names alone. See the [Linux AMDGPU UAPI](https://docs.kernel.org/gpu/amdgpu/driver-core.html) and [AMD ISA documentation](https://gpuopen.com/amd-isa-documentation/).
- `vulkaninfo --show-formats`: match `deviceID`, compare device features, properties, queue codec operations and **optimal** tiling feature bits. Optimal tiling support is not proof that a linear Sapphire attachment works. Recheck with driver updates.
- `TMPDIR=/tmp bash tests/test_bifrost_formats_live.sh` ran the [dual-device fixture](../tests/test_bifrost_formats_live.sh) on the 610M first, then the 6700 XT with PM4 validation. Both returned `FORMATS_AMD_HASH=405816ff18fee6b`, `LIT_PX=3335`, `RES_ALIVE=0`; the fixture reported no AMDGPU errors. This exercises native BC1/4/7, mip selection, ASTC fallback and rendering, not the unimplemented features or performance parity.
