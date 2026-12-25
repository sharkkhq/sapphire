# Sapphire Portable GPU Shaders (`shader ... end`)

This specification defines Sapphire's backend-agnostic GPU shader language extension — elevating the freestanding portable IR (`std/gpu/shader_ir.asm`) into a first-class, zero-overhead assembly construct that lowers to multiple GPU ISAs from a single source definition.

> **Core Invariant:** *Abstract notation, never machine behavior.* A `shader` block declares explicit virtual registers, explicit buffer/texture bindings, explicit scalar uniforms, and deterministic operations. It emits **0 bytes** on declaration or `import`, and lowers 1:1 to inspectable GPU machine code (`sapphire expand`, `--list`, `--map`) only where explicitly emitted via `emit`.

---

## 1. Two-Tier Architecture (Implemented & Silicon-Proven)

1. **Tier 1 — Freestanding Portable IR (`std/gpu/shader_ir.asm`) & Lowering Backends:**
   - `std/gpu/shader_ir.asm`: Fixed 8-byte `ShaderIrOp { op: u8, dst: u8, src0: u8, src1: u8, imm32: u32 }` stream (70 opcodes `0..69`) over virtual 32-bit registers `v0..v127`, abstract storage buffers `buf0..buf3`, scalar uniforms `u0..u63`, 2D textures `tex0..tex3`, and portable system IDs (`LOCAL_ID`, `WG_ID`, `GLOBAL_ID`, vertex attributes `IN_POS`/`IN_COL`/`IN_UV`, and `INSTANCE_ID`).
   - `std/gpu/adreno/ir3.asm`: Freestanding lowering backend emitting native 64-bit Qualcomm Adreno A7xx `ir3` machine code + `ShaderArtifact` metadata (silicon-proven on Qualcomm Adreno X1-85).
   - `std/gpu/amd/rdna.asm`: Freestanding lowering backend emitting native 32/64-bit AMD RDNA 2 (`gfx1030`) and RDNA 3 (`gfx1100`) Wave32 machine code + `ShaderArtifact` metadata (silicon-proven on AMD Radeon RX 6700 XT / 610M).
   - `std/gpu/nvidia/sass.asm`: Freestanding lowering backend emitting native 128-bit NVIDIA SASS machine code covering Volta (SM70), Turing (SM75), Ampere (SM80/SM86), and Ada Lovelace (SM89) continuously + `ShaderArtifact` metadata, paired with QMD v2.2/v3.0, SPH v3/v4, TIC/TSC, Nouveau DRM (`VM_BIND` + `EXEC`), and RM/nvdriver GPFIFO backends (`--gpu nvidia_sm80`).
   - `std/gpu/nvidia/sass64.asm`: Freestanding table-driven pre-Volta 64-bit NVIDIA SASS backend covering Kepler A (`--gpu nvidia_sm30`, SM30 6-bit GPRs, 7+1 bundles, QMD v0.6, TIC v1), Kepler B (`--gpu nvidia_sm35`, SM32/SM35/SM37 8-bit GPRs, 7+1 bundles, QMD v0.6/v1.7), and Maxwell + Pascal (`--gpu nvidia_sm50`, SM50–SM62 8-bit GPRs, 3+1 scoreboard bundles, QMD v1.7/v2.1, TIC v2) sharing the unified Nouveau DRM / RM backends.
   - `std/gpu/intel/eu.asm`: Freestanding table-driven 3-ISA Intel EU backend covering Gen8/Gen9 (`--gpu intel_gen9`, Broadwell/Skylake–Comet Lake, `Pre_Xe` 32B GRF, SIMD8, HDC1 A64, `GPGPU_WALKER`), Gen12.0 (`--gpu intel_gen12`, Tiger/Rocket/Alder/Raptor Lake & DG1, `Xe` 32B GRF, SIMD8, 8-bit SWSB, HDC1 A64, `GPGPU_WALKER`), Gen12.5/12.7 (`--gpu intel_xe`, Arc Alchemist/Meteor Lake/Arrow Lake, `Xe` 32B GRF, SIMD8, multi-pipe SWSB, LSC A64, 39-dw `COMPUTE_WALKER`), and Xe2/Xe3 (`--gpu intel_xe2`, Lunar Lake/Arc Battlemage/Panther Lake/Wildcat Lake/Nova Lake-U, `Xe2` 64B GRF, SIMD16 min, 10-bit SWSB, LSC A64, 40-dw `COMPUTE_WALKER`), paired with `std/gpu/intel/{cmd,compute,gfx}.asm` and the unified `i915` + `xe` Linux DRM backend (`std/gpu/backend/intel_drm.asm`). See [`docs/intel-gpu-architecture.md`](intel-gpu-architecture.md).
   - `std/gpu/spirv.asm`: Freestanding lowering backend emitting Khronos SPIR-V 1.0 / Vulkan 1.0 binary modules.
2. **Tier 2 — First-Class Language Extension (`src/shader.asm`):**
   - Declarative `shader compute|vertex|fragment <name> ... end` blocks and `emit [mod.]<name> as <target>` (including `emit [mod.]<name> as gpu.target` with `--gpu <target>`).
   - Implemented directly in the self-hosted assembler (`src/shader.asm`, built natively via `make` for `aapcs64` and `sysv_x64`; C17 bootstrap seed in `bootstrap/`), delegating directly to the contract-verified `std/gpu/` lowering backends and recording shader provenance metadata for `defogger`.

---

## 2. Syntax & Semantics

### Declaration (`0 bytes emitted`)

```asm
shader compute xor_rgba, local=(8, 8, 1)
    buffer  fb    @ 0          // abstract storage buffer id 0 (0..3)
    uniform width @ 0          // scalar u32 uniform slot 0 (0..63)

    let gx @ v0, gy @ v1, w @ v2, idx @ v3, off @ v4
    let b  @ v5, g8 @ v6, b16 @ v7, px @ v8

    gx  = global_id.x
    gy  = global_id.y
    w   = width
    idx = gy * w
    idx = idx + gx
    off = idx << 2

    b   = gx ^ gy              // bitwise XOR uses `^` (matching Sapphire expressions)
    g8  = gy << 8
    b16 = b << 16
    px  = gx | g8
    px  = px | b16
    px  = px | 0xff000000

    store32 fb[off], px
    end_shader
end
```

### Key Lexical & Grammar Rules (Aligned with [`docs/scoped-assembly-extensions.md`](scoped-assembly-extensions.md))

- **Block opener**: `shader compute <name>, local=(lx, ly, lz) [, shared=<bytes>]`, `shader vertex <name>`, or `shader fragment <name>`. `shader` is registered in `is_end_closed_opener()` in `src/core.asm` so conditional skipping (`if_arch ... end`) handles nested `end` tokens accurately.
- **Zero-byte declaration & module export**: Like `region`, declaring a `shader` advances `$` by **0 bytes** and may live inside any `import`ed module (`import "shaders/xor.asm" as sh`).
- **Explicit virtual registers (`v0..v127`) & host-independent naming**: No implicit register allocation or hidden spilling. `let alias @ vN`, `buffer` (`0..3`), `uniform` (`0..63`), and `texture` (`0..3`) names are validated against a fixed, host-CPU-independent shader keyword/register set — never against host AArch64/x86-64 register names — so portable shaders assemble identically under `--target aarch64` and `--target x86`.
  - On Adreno A7xx (`adreno_a7xx`), virtual registers cap at `v0..v31`: shaders using only `v0..v15` allocate `full_regs=6` (scratch `r5`), while shaders using `v16..v31` automatically promote to `full_regs=10` (scratch `r9`).
  - On AMD RDNA 2/3 (`amd_rdna2`, `amd_rdna3`), virtual registers scale dynamically up to `v0..v127`.
- **Explicit operators** (1:1 correspondence to `ShaderIrOp`):
  - **Assignments & system inputs**: `d = s` (vreg copy), `d = <const_expr>` (32-bit integer immediate), `d = [+-]<float_literal>` (exact IEEE-754 `f32` bit pattern), `d = uniform_name`, `d = local_id.{x,y,z} | wg_id.{x,y,z} | global_id.{x,y,z}`, `d = in_pos.{x,y,z,w} | in_col.{x,y,z,w} | in_uv.{x,y,z,w} | instance_id` (vertex inputs).
  - **32-bit unsigned ALU**: `d = a + b`, `d = a - b`, `d = a * b` (exact modular `u32`), `d = a & b`, `d = a | b`, `d = a ^ b` (binary XOR; `~` remains unary constant NOT inside `<const_expr>`).
  - **Immediate ALU / shifts**: `d = a << k`, `d = a >> k` (logical unsigned), `d = a + <const_expr>`, `d = a - <const_expr>`, `d = a & <const_expr>`, `d = a | <const_expr>`.
  - **IEEE-754 `f32` ALU, SFU, transcendentals, FP16, derivatives & conversions**:
    - Packed integer dot products (Sapphire `amd_rdna2` and `shader_ir`): `dot4_i8(a, b, acc)` and `dot4_u8(a, b, acc)` take three registers. Multiply corresponding signed or unsigned bytes of `a` and `b`, then add all four products to `acc` modulo 2^32. Each lowers to one non-saturating RDNA 2 VOP3P instruction. Other native targets reject these operations.
    - Binary/ternary: `fadd`, `fsub`, `fmul`, `fmin`, `fmax`, `fma`, `fnma`, `sel(cond, a, b)`, `cmp` (`<u32|f32|s32>`), `pack_f16(lo, hi)` (immediate float operands fold into `SH_OP_FADD_IMM`..`SH_OP_FRSUB_IMM`, `SH_OP_FMAMK`, `SH_OP_FMAAK`).
    - Unary: `fneg`, `fabs`, `ffloor`, `ffract`, `frcp`, `frsq`, `fsqrt`, `fsin`, `fcos`, `fsin_turn`, `fcos_turn`, `fexp2`, `flog2`, `f16_lo`, `f16_hi`, `ddx`, `ddy`, `u32_to_f32`, `f32_to_u32`, `s32_to_f32`, `f32_to_s32`.
  - **Wave32 compute** (`amd_rdna2` and `shader_ir`): `subgroup_ballot(v)` returns a `u32` mask with bit `i` set when lane `i` is active and its register is nonzero. `subgroup_count(v)` counts set bits in that ballot (0–32); `subgroup_exclusive_count(v)` counts only those below the caller's lane ID (0–31), giving each voting lane its zero-based position for compaction. `subgroup_broadcast_first(v)` copies all 32 bits from the lowest active lane. `subgroup_shuffle(v, lane)` copies all 32 bits from lane `lane & 31` in the same wave. Each caller can select a different lane; the result is undefined if the selected lane is inactive. `subgroup_add(v)` sums all active lanes. `subgroup_inclusive_add(v)` sums active lanes through the caller; `subgroup_exclusive_add(v)` sums only lower active lanes. These sums wrap modulo 2^32, with zero for an empty prefix. All subgroup operations use the active lanes at the instruction, including inside divergent branches, and allow the destination to alias an input. Other native targets reject these operations.
    - `subgroup_umin(v)` and `subgroup_umax(v)` reduce unsigned 32-bit values across active lanes. `subgroup_inclusive_umin(v)` and `subgroup_inclusive_umax(v)` include the current lane; `subgroup_exclusive_umin(v)` and `subgroup_exclusive_umax(v)` use only earlier active lanes. Empty prefixes yield `0xffffffff` for minimum and `0` for maximum.
    - `subgroup_smin(v)` and `subgroup_smax(v)` compare signed 32-bit values. `subgroup_inclusive_smin(v)` and `subgroup_inclusive_smax(v)` include the current lane; `subgroup_exclusive_smin(v)` and `subgroup_exclusive_smax(v)` use only earlier active lanes. Empty prefixes yield `0x7fffffff` for minimum and `0x80000000` for maximum. If you need all three results for one input and know the active lanes, [reuse the inclusive scan](rdna2-feature-audit.md#wave32-signed-minimum-and-maximum): shuffle its last active lane for the reduction and the previous active lane for the exclusive prefix. At the first active lane, select a valid shuffle source and replace its result with the identity.
    - `subgroup_fmin(v)` and `subgroup_fmax(v)` reduce `f32` values across active lanes. `subgroup_inclusive_fmin(v)` and `subgroup_inclusive_fmax(v)` include the current lane; `subgroup_exclusive_fmin(v)` and `subgroup_exclusive_fmax(v)` use only earlier active lanes. Each input is combined with the identity using native `fmin` or `fmax`. Empty prefixes and all-NaN inputs yield positive infinity for minimum and negative infinity for maximum. Subnormal handling follows the shader's floating-point mode.
    - `subgroup_fadd(v)`, `subgroup_inclusive_fadd(v)` and `subgroup_exclusive_fadd(v)` are the `f32` counterparts. RDNA 2 replaces inactive inputs with +0, then scans two 16-lane rows in parallel, adding the prior step's values from 1, 2, 4 and 8 lanes below (zero outside the row). The total adds the two row totals. Prefix scans add the first row total to the upper row; the exclusive scan shifts each row's prefixes right one lane with zero fill before that addition. Each addition rounds in the shader's floating-point mode, so results can differ from a sequential sum.
  - **Structured control flow** (max nesting `32`): `if <u32|f32|s32> a <cmp> b then ... [else ...] end`, `while <u32|f32|s32> a <cmp> b do ... end` (`<`, `<=`, `>`, `>=`, `==`, `~=`, `!=`), lowered to hardware predicates/exec-mask stacks (`p0.x` + `(jp)` on Adreno; Wave32 `exec_lo` stack on RDNA 2/3; `OpSelectionMerge`/`OpLoopMerge` in SPIR-V).
  - **Memory & synchronization**: `store32 buf[byte_off], val`, `d = load32 buf[byte_off]`, `store_shared32 [byte_off], val`, `d = load_shared32 [byte_off]` (LDS up to `32768` bytes via `shared=<bytes>`), `barrier`, `d = atomic_add32 buf[byte_off], val`.
  - **Hardware 3D rasterization & texturing**:
    - `shader vertex`: `in_pos.{x,y,z,w}` (Location 0 / Adreno `r0.xyzw`), `in_col.{x,y,z,w}` (Location 1 / Adreno `r1.xyzw` — aliases `v0..v3` on Adreno, copy before writing `v0..v3`), `in_uv.{x,y,z,w}` (Location 2 / Adreno `r2.xyzw`), `instance_id` (GPU-driven instanced rendering); clip pos output `v4..v7`, varying outputs `v8..v19`.
    - `shader fragment`: `texture <name> @ <0..3>` (classic RDNA2: 0..15) (`DescriptorSet 0, Binding 4..7` combined image sampler in SPIR-V; Adreno `TPL1` `s#idx, t#idx`; AMD RDNA `SQ_IMG_RSRC`/`SQ_IMG_SAMP`), `d = bary(slot)` / `d = bary_last(slot)`, `(r, g, b, a) = sample2d(tex, u, v)` (4 consecutive vregs `vN..vN+3`), MRT0 RGBA output `v0..v3`.
    - Classic `amd_rdna2`: `(v0, v1, v2, v3) = gather2d(tex, u, v, 0)` returns one component (constant 0..3 for RGBA) from the four neighboring texels, without interpolating them. Relative to `floor(uv * mip_size - 0.5)`, the offsets are `(0,1), (1,1), (1,0), (0,0)`. Use `gather2d_lz(tex, u, v, component)` or `sample2d_lz(tex, u, v)` to request LOD zero instead of fragment derivatives. Vertex and compute already use LOD zero. The same 4-register tuple and texture binding rules apply. Do not mix these operations with V2 bindless/BDA operations.
    - Classic `amd_rdna2` comparison tuples take an f32 reference register: `(v0, v1, v2, v3) = sample2d_c(tex, u, v, ref)`. Read `v0` for the filtered result of comparing `ref` against red **before** interpolation (hardware PCF). `gather2d_c(tex, u, v, ref)` returns the four unfiltered comparison results in gather order. `sample2d_c_lz` and `gather2d_c_lz` request LOD zero. All four use the sampler comparison function, not a component index. They have the same stage and target restrictions as `gather2d`.
    - Paired with `std/gpu/adreno/gfx.asm` (Adreno A7xx), `std/gpu/amd/gfx.asm` (AMD RDNA 2/3), and the unified `import "std/gpu/backend.asm" as gpu` selector.
  - **Termination**: `end_shader` (must appear outside open `if`/`while` blocks).

---

## 3. Target-Explicit Emission (`emit ... as <target>`)

Emitting a shader selects its exact target binary format at the emission site — either explicitly or via `gpu.target` when `--gpu <target>` is passed to `sapphire build`:

```asm
align 128
sh_xor_gpu:
    emit xor_rgba as gpu.target       // lowers to the active --gpu target (e.g. amd_rdna2, adreno_a7xx)

// Explicit target selection:
// sh_xor_adreno:      emit xor_rgba as adreno_a7xx  // native 64-bit Qualcomm Adreno A7xx ir3 machine code
// sh_xor_rdna2:       emit xor_rgba as amd_rdna2    // native AMD RDNA 2 (GFX10.3 / gfx1030) Wave32 code
// sh_xor_rdna3:       emit xor_rgba as amd_rdna3    // native AMD RDNA 3 (GFX11 / gfx1100) Wave32 code
// sh_xor_intel_gen9:  emit xor_rgba as intel_gen9   // native Intel Gen8/Gen9 Pre_Xe SIMD8 EU code
// sh_xor_intel_gen12: emit xor_rgba as intel_gen12  // native Intel Gen12.0 Xe SIMD8 EU code
// sh_xor_intel_xe:    emit xor_rgba as intel_xe     // native Intel Gen12.5/12.7 Xe SIMD8 EU code (Arc Alchemist/MTL/ARL)
// sh_xor_intel_xe2:   emit xor_rgba as intel_xe2    // native Intel Xe2/Xe3 SIMD16 EU code (LNL/Arc Battlemage/PTL/WCL/NVL-U)
// sh_xor_spv:         emit xor_rgba as spirv10      // SPIR-V 1.0 binary module
// sh_xor_ir:          emit xor_rgba as shader_ir    // raw 8-byte ShaderIrOp[] table (for runtime lowering)
```

Supported targets: `adreno_a7xx`, `amd_rdna2`, `amd_rdna3`, `nvidia_sm30`, `nvidia_sm35`, `nvidia_sm50`, `nvidia_sm80`, `intel_gen9`, `intel_gen12`, `intel_xe`, `intel_xe2`, `spirv10`, `shader_ir` (plus `gpu.target`).

For family-level conditional assembly across all 4 Intel targets, use `if_gpu intel ... end` (which matches `intel_gen9`, `intel_gen12`, `intel_xe`, and `intel_xe2`). When importing `std/gpu/backend.asm as gpu`, `gpu.WAVE_SIZE` reflects the target's native subgroup width (`8` on `intel_gen9`, `intel_gen12`, and `intel_xe`; `16` on `intel_xe2`), and `std/gpu/backend/intel_drm.asm` automatically selects `i915` (48-bit softpin) or `xe` (`VM_BIND` + syncobj) at runtime via `DRM_IOCTL_VERSION`.

For renderer-managed Hydro materials, see [Bifrost shader pairs and program tables](bifrost.md#authoring-a-material).

### Emitted Metadata Constants

When a label `<lbl>:` *immediately* precedes `emit <shader> as <target>` (or via an explicit `, meta=<prefix>` parameter — never inheriting an unrelated earlier function label from `cur_scope`), `emit` defines 12 compile-time assembly constants matching `ShaderArtifact`:

| Symbol | Meaning | Example (`adreno_a7xx`) |
| :--- | :--- | :--- |
| `<lbl>.SIZE` | Aligned code byte length | `512` (multiple of `128`) |
| `<lbl>.INSTRLEN` | Target instruction-cache units | `4` (`SIZE / 128`) |
| `<lbl>.FULLREGS` | Per-fiber 32-bit register footprint | `6` (`r0..r5`, excluding `r48` shared) |
| `<lbl>.CONSTVEC4S` | Constant file size in vec4s | `4` |
| `<lbl>.BUF_CBASE` | First scalar const slot for buffer VA lo/hi | `0` |
| `<lbl>.USER_CBASE` | First scalar const slot for user uniform 0 | `2` (`num_bufs * 2`) |
| `<lbl>.OP_COUNT` | Number of portable `ShaderIrOp` instructions | `14` |
| `<lbl>.NUM_BUFS` | Buffer slot count (`max_buf_id + 1`, or `0` if none) | `1` |
| `<lbl>.LOCAL_X/Y/Z` | Declared workgroup dimensions | `8, 8, 1` |
| `<lbl>.BRANCHSTACK` | Hardware SIMT branch-stack slots (`max_cf_depth * 2`) | `8` |

This eliminates manual synchronization between shader code and host dispatch descriptors (`CsDispatchDesc` / Adreno PM4 / AMDGPU CS).

---

## 4. Target Backend Lowering Matrix

| Portable Concept | `adreno_a7xx` (`std/gpu/adreno/ir3.asm`) | `amd_rdna2` / `amd_rdna3` (`std/gpu/amd/rdna.asm`) | `intel_gen9` / `intel_gen12` / `intel_xe` / `intel_xe2` (`std/gpu/intel/eu.asm`) | `spirv10` (`std/gpu/spirv.asm`) |
| :--- | :--- | :--- | :--- | :--- |
| `v0..vN` | `r1.x..r8.w` (`v0..v31`; `r5`/`r9` scratch) | `v4..v19` / `v4..v131` (dynamic VGPRs + scratch) | GRFs (`32B` SIMD8 on Gen9/12/Xe; `64B` SIMD16 on Xe2/Xe3) | Function-scope `OpVariable` SSA IDs |
| `local_id.xyz` | `r0.x..z` (`LOCALIDREGID=0`) | `v0..v2` (`TIDIG_COMP_CNT=2`) | Gen9/12: derived from `r10.0` subgroup ID; Xe/Xe2: `r1..r3:uw` (`Generate Local ID`) | `LocalInvocationId` |
| `wg_id.xyz` | `r48.x..z` (`WGIDCONSTID=0xc0`) | `s16..s18` (`TGID_X/Y/Z_EN=1`) | `r0.1`, `r0.6`, `r0.7` (`r0` thread payload) | `WorkgroupId` |
| `buf0..buf3` | 64-bit VA in `c[id*2..id*2+1]` + carry `cmps.u.lt` + `stg.u32`/`ldg.u32` | 64-bit VA in `s[0..7]` + `global_store_b32`/`global_load_b32` | Gen9/12: CURBE `r1` + HDC1 A64; Xe/Xe2: inline arg VA `r4.0..1` + LSC UGM A64 | `StorageBuffer` (`Set 0, Binding 0..3`) |
| `uniform 0..63` | `c[num_bufs*2 + slot]` via `CP_LOAD_STATE6_FRAG` | `s[8..15]` user SGPRs / UBO buffer | Gen9/12: CURBE `r2..r9`; Xe/Xe2: LSC UGM load from inline arg VA `r4.0..1` | `PushConstant` block member |
| `a * b` (`u32`) | 3× `mull.u` (16×16->32) + `shr.b`/`shl.b` + 2× `add.u` | `v_mul_lo_u32` | 3-insn 32×16 `mul`/`mul`/`add` (scalar-width safe pre-Xe3P) | `OpIMul` |
| Hazards / Sync | `(rpt3)nop` / `(rpt5)nop` / `(ss)nop` / `(sy)(ss)nop` | `s_waitcnt vmcnt(0)` / `lgkmcnt(0)` / `s_barrier` | Gen9: HW scoreboard + `HDC0` fence + `wait n0.0`; Gen12/Xe/Xe2: 8/10-bit SWSB + SLM fence + `sync.bar` | Implicit SSA / `OpControlBarrier` |

---

## 5. Tooling, Examples & Verification

- **Self-hosted assembler & parity**: `src/shader.asm` parses `shader ... end` into `ShaderIrOp[]` and invokes `std/gpu/adreno/ir3.asm`, `std/gpu/amd/rdna.asm`, `std/gpu/nvidia/{sass,sass64}.asm`, `std/gpu/intel/eu.asm`, or `std/gpu/spirv.asm` directly, built via `make` with self-hosted fixed-point parity (`make check` / `make test-gpu` / `tests/test_gpu.sh`). See [`docs/intel-gpu-architecture.md`](intel-gpu-architecture.md) for Intel Gen4→Xe3 EU encoding, GenXML command-streamer, and `i915`/`xe` DRM details.
- **Debugger provenance (`defogger`)**: `emit ... as ...` records shader provenance metadata (`ShaderProvRec`, `ShaderRegRec` in `std/gpu/shader_ir.asm`) into the Defogger v1 (`DFGR`) `SHADERS` table for inspection in `defogger`.
- **GLSL ES 3.00 & VFX.LAB frontend (`tools/glsl2sapphire.py`)**: Optional offline translator lowering GLSL ES 3.00 shaders and VFX.LAB presets into portable `shader compute ... end` assembly (`emit ... as gpu.target`).
- **Showcase & silicon-proven examples (`examples/gpu/`)**:
  - **The Aquarium (`examples/gpu/aquarium.asm`, `make aquarium`)**: Bare-metal multi-exhibit procedural shader showcase combining GLSL-Studies exhibits (`examples/gpu/aquarium_shaders/`) with the **VFX.LAB** bare-metal HDR 3D rasterizer + Dual-Kawase bloom engine (`examples/gpu/vfxlab_engine.asm`), zero libc/Mesa/Vulkan/OpenGL, over zero-copy Wayland DMA-BUF / X11-SHM (`std/gpu/swapchain.asm`).
  - **GPU-driven rendering (`examples/gpu/amd_gpu_driven.asm`)**: Compute frustum culling + `PKT3_DRAW_INDEX_INDIRECT` + `instance_id` on AMD RDNA 2.
  - **Cross-GPU 3D & PBR**: `examples/gpu/adreno_hw_3d_cube.asm`, `examples/gpu/adreno_hw_tex_pbr.asm`, `examples/gpu/adreno_gltf_render.asm`, `examples/gpu/adreno_gltf_viewer_win.asm`, `examples/gpu/amd_hw_3d_cube.asm`, `examples/gpu/amd_hw_tex_pbr.asm`, `examples/gpu/amd_pbr_viewer.asm`.
