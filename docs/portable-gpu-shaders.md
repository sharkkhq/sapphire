# Kyogre Portable GPU Shaders (`shader ... end`)

This specification defines a backend-agnostic GPU shader language extension for Kyogre — elevating the freestanding runtime IR proven in Phase 2 (`std/gpu/shader_ir.asm` + `std/gpu/adreno/ir3.asm`) into a first-class, zero-overhead assembly construct that targets multiple GPU ISAs from one source definition.

> **Core Invariant:** *Abstract notation, never machine behavior.* A `shader` block declares explicit virtual registers, explicit buffer bindings, explicit scalar uniforms, and deterministic operations. It emits **0 bytes** on declaration or `import`, and lowers 1:1 to inspectable GPU machine code (`--expand`, `--list`, `--map`) only where explicitly emitted via `emit`.

---

## 1. Two-Tier Strategy (Runtime IR Today -> Assembler Extension Next)

1. **Tier 1 — Freestanding Portable IR (Implemented & Silicon-Proven in Phase 2):**
   - `std/gpu/shader_ir.asm`: Fixed 8-byte `ShaderIrOp { op: u8, dst: u8, src0: u8, src1: u8, imm32: u32 }` stream over virtual 32-bit registers `v0..v15`, abstract storage buffers `buf0..buf3`, scalar uniforms `u0..u7`, and portable system IDs (`LOCAL_ID`, `WG_ID`, `GLOBAL_ID`).
   - `std/gpu/adreno/ir3.asm`: Freestanding lowering backend emitting native 64-bit Adreno A7xx `ir3` machine code + `ShaderArtifact` metadata (65,536-thread live silicon proof on Qualcomm Adreno X1-85 in `examples/gpu/adreno_compute_ppm.asm`).
2. **Tier 2 — First-Class Language Extension (This Spec):**
   - Adds declarative `shader compute <name>, local=(x, y, z) ... end` blocks and `emit [mod.]<name> as <target>` to both `src/` (C17) and `selfhost/` (AArch64), reusing the exact 8-byte `ShaderIrOp` intermediate form and lowering rules proven in Tier 1.

---

## 2. Syntax & Semantics

### Declaration (`0 bytes emitted`)

```asm
shader compute xor_rgba, local=(8, 8, 1)
    buffer  fb    @ 0          // abstract storage buffer id 0 (0..3)
    uniform width @ 0          // scalar u32 uniform slot 0 (0..7)

    let gx @ v0, gy @ v1, w @ v2, idx @ v3, off @ v4
    let b  @ v5, g8 @ v6, b16 @ v7, px @ v8

    gx  = global_id.x
    gy  = global_id.y
    w   = width
    idx = gy * w
    idx = idx + gx
    off = idx << 2

    b   = gx ^ gy              // bitwise XOR uses `^` (matching Kyogre expressions)
    g8  = gy << 8
    b16 = b << 16
    px  = gx | g8
    px  = px | b16
    px  = px | 0xff000000

    store32 fb[off], px
    end_shader
end
```

### Key Lexical & Grammar Rules (Aligned with `docs/scoped-assembly-extensions.md`)

- **Block opener**: `shader compute <name>, local=(lx, ly, lz) [, shared=<bytes>]`, `shader vertex <name>`, or `shader fragment <name>`. `shader` is registered in `is_end_closed_opener()` in `src/core.asm` so conditional skipping (`if_arch ... end`) handles nested `end` tokens accurately.
- **Zero-byte declaration & module export**: Like `region`, declaring a `shader` advances `$` by **0 bytes** and may live inside any `import`ed module (`import "shaders/xor.asm" as sh`).
- **Explicit virtual registers (`v0..v31`) & host-independent naming**: No implicit register allocation or hidden spilling. `let alias @ vN`, `buffer`, and `uniform` (`0..15`) names are validated against a fixed, host-CPU-independent shader keyword/register set (`v0..v31`, `local_id`, `wg_id`, `global_id`, `in_pos`, `in_col`, `bary`, `bary_last`, `buffer`, `uniform`, `load32`, `store32`, `load_shared32`, `store_shared32`, `barrier`, `atomic_add32`, `end_shader`, `u32`/`f32`/`s32`, and math builtins) — never against host AArch64/x86-64 register names — so portable shaders assemble identically under `--arch aarch64` and `--arch x86`. On Adreno A7xx, shaders using only `v0..v15` allocate `full_regs=6` (scratch `r5`), while shaders using `v16..v31` automatically promote to `full_regs=10` (scratch `r9`).
- **Explicit operators**: One machine operation per statement (exact 1:1 correspondence to `ShaderIrOp`):
  - Assignments: `d = s` (vreg copy), `d = <const_expr>` (32-bit integer immediate), `d = [+-]<float_literal>` (exact IEEE-754 `f32` bit pattern), `d = uniform_name`, `d = local_id.{x,y,z} | wg_id.{x,y,z} | global_id.{x,y,z}`, `d = in_pos.{x,y,z,w} | in_col.{x,y,z,w}` (vertex attributes)
  - 32-bit unsigned ALU: `d = a + b`, `d = a - b`, `d = a * b` (exact modular `u32`), `d = a & b`, `d = a | b`, `d = a ^ b` (binary XOR; `~` remains unary constant NOT inside `<const_expr>`)
  - Immediate ALU / shifts: `d = a << k`, `d = a >> k` (logical unsigned), `d = a + <const_expr>`, `d = a - <const_expr>`, `d = a & <const_expr>`, `d = a | <const_expr>`
  - IEEE-754 `f32` ALU, SFU & conversions (**Phase 3, Proven**): `fadd(a, b)`, `fsub(a, b)`, `fmul(a, b)`, `fmin(a, b)`, `fmax(a, b)`, `fma(a, b, c)`, `fneg(a)`, `fabs(a)`, `ffloor(a)`, `frcp(a)`, `frsq(a)`, `fsqrt(a)`, `u32_to_f32(a)`, `f32_to_u32(a)`, `s32_to_f32(a)`, `f32_to_s32(a)`
  - Structured control flow (**Phase 3, Proven**, max nesting 16): `if <u32|f32|s32> a <cmp> b then ... [else ...] end`, `while <u32|f32|s32> a <cmp> b do ... end` (`<`, `<=`, `>`, `>=`, `==`, `~=`, `!=`), lowered to hardware predicates (`p0.x`), `(jp)` reconvergence markers, and `<lbl>.BRANCHSTACK`
  - Memory & synchronization (**Track 3, Proven**): `store32 buf[byte_off], val`, `d = load32 buf[byte_off]`, `store_shared32 [byte_off], val`, `d = load_shared32 [byte_off]`, `barrier`, `d = atomic_add32 buf[byte_off], val`
  - Hardware 3D rasterization & texturing (**Tracks 4–5, Proven**):
    - `shader vertex`: `in_pos.{x,y,z,w}` -> `r0.xyzw` (SPIR-V Location 0), `in_col.{x,y,z,w}` -> `r1.xyzw` (Location 1 — aliases `v0..v3` on Adreno, copy before writing `v0..v3`), `in_uv.{x,y,z,w}` -> `r2.xyzw` (Location 2); clip pos output `v4..v7` (`gl_PerVertex.Position` / `r2.xyzw`), varying outputs `v8..v19` (Locations 0..2 / `r3..r5.xyzw`); `uniform 0..15` = 4×4 MVP in `c0..c15` (SPIR-V `PushConstant` `u32[16]`).
    - `shader fragment`: `texture <name> @ <0..3>` (`DescriptorSet 0, Binding 4..7` combined image sampler in SPIR-V, non-overlapping with `buffer @ 0..3` at `Binding 0..3`; Adreno `TPL1` `s#idx, t#idx`), `d = bary(slot)` / `d = bary_last(slot)` (`bary.f [(ei)]` on Adreno; Location `slot/4` component `slot%4` in SPIR-V), `(r, g, b, a) = sample2d(tex, u, v)` (4 consecutive vregs `vN..vN+3`; Cat5 `sam.f32` on Adreno, `OpImageSampleImplicitLod` in SPIR-V), MRT0 RGBA output `v0..v3` (Location 0 / `r1.xyzw`).
    - Paired with `std/gpu/adreno/gfx.asm` (`GfxTexDesc`, `GfxDrawExt`, `gfx_emit_draw_ex` supporting 4/8/12 varyings, 2/3 attrs, `color_swap` RGBA8/BGRA8, and indirect/direct `TPL1` textures) — proven on live Adreno X1-85 (`examples/gpu/adreno_hw_3d_cube.asm`, `examples/gpu/adreno_hw_tex_pbr.asm`, `examples/gpu/adreno_gltf_viewer_win.asm`).
  - Termination: `end_shader` (must appear outside open `if`/`while` blocks)
- **Targets (Proven)**: `adreno_a7xx` (compute + vertex + fragment + `TPL1` `sample2d`), `spirv10` (compute + vertex + fragment + `sample2d` + LDS/barrier/atomics), and `shader_ir` (raw 8-byte portable IR stream).

---

## 3. Target-Explicit Emission (`emit ... as <target>`)

Emitting a shader selects its exact target binary format at the emission site:

```asm
align 128
sh_xor_adreno:
    emit xor_rgba as adreno_a7xx      // native 64-bit Qualcomm Adreno A7xx ir3 machine code

// Same portable shader, other targets:
// sh_xor_ir:    emit xor_rgba as shader_ir    // raw 8-byte ShaderIrOp[] table (for runtime lowering)
// sh_xor_rdna3: emit xor_rgba as amd_rdna3    // native AMD RDNA 3 (gfx1100) machine code
// sh_xor_xe:    emit xor_rgba as intel_xe     // native Intel Gen12 / Xe2 EU machine code
// sh_xor_spv:   emit xor_rgba as spirv10      // SPIR-V 1.0 binary module
```

### Emitted Metadata Constants

When a label `<lbl>:` *immediately* precedes `emit <shader> as <target>` (or via an explicit `meta=<prefix>` parameter — never inheriting an unrelated earlier function label from `cur_scope`), `emit` defines compile-time assembly constants matching `ShaderArtifact`:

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

This eliminates manual synchronization between shader code and host dispatch descriptors (`CsDispatchDesc` / PM4 / AMDGPU CS / Intel `COMPUTE_WALKER`).

---

## 4. Target Backend Lowering Matrix

| Portable Concept | `adreno_a7xx` (`ir3`, **Proven**) | `amd_rdna3` (`gfx1100`) | `intel_xe` (`Gen12/Xe2 EU`) | `spirv10` (Vulkan) |
| :--- | :--- | :--- | :--- | :--- |
| `v0..v15` | `r1.x..r4.w` (`r5` scratch) | `v4..v19` (`v20..v23` scratch) | `r4..r19` GRFs | SSA IDs / `OpVariable` |
| `local_id.xyz` | `r0.x..z` (`LOCALIDREGID=0`) | `v0` (packed 10-bit XYZ in RDNA3) | `r1..r2` per-thread payload | `LocalInvocationId` |
| `wg_id.xyz` | `r48.x..z` (`WGIDCONSTID=0xc0`) | `s0..s2` (SGPR workgroup IDs) | `r0.1/6/7` thread group ID | `WorkgroupId` |
| `buf0..buf3` | 64-bit VA in `c[id*2..id*2+1]` + carry `cmps.u.lt` + `stg.u32`/`ldg.u32` | 64-bit VA in `s[base]` + `global_store_b32` / `buffer_store_b32` | Stateless `send` dataport write/read (A64) | Descriptor `StorageBuffer` binding `id` |
| `uniform 0..7` | `c[num_bufs*2 + slot]` via `CP_LOAD_STATE6_FRAG` | `s[user_data + slot]` | Inline/curbe GRF push constants | `PushConstant` block member |
| `a * b` (`u32`) | 3× `mull.u` (16×16->32) + `shr.b`/`shl.b` + 2× `add.u` | `v_mul_lo_u32` | `mul` (16×32 decomposition) | `OpIMul` |
| Hazards / Sync | `(rpt3)nop` / `(rpt5)nop` / `(ss)nop` / `(sy)(ss)nop` | `s_waitcnt vmcnt(0)` | SWSB (`@1`, `$0.dst`) scoreboard tokens | Implicit SSA |

---

## 5. `kyogre advise` & Self-Host Implementation Plan

1. **Static Validation (`kyogre advise`)**:
   - Reject uninitialized virtual register reads (`vN` read before write), out-of-range buffer/uniform/register indices, missing `end_shader`, and `local_x * local_y * local_z > target_max_workgroup_size`.
   - Report target shader footprint (`code_bytes`, `full_regs`, `const_vec4s`) in `--map`.
2. **Keeping `selfhost/` Compact and Parity-Verified**:
   - The frontend parser in `src/asm_core.c` and `selfhost/core.asm` lowers `shader ... end` strictly into the fixed 8-byte `ShaderIrOp[]` buffer (~150 LOC of parser logic).
   - `emit <name> as shader_ir` dumps the raw portable `ShaderIrOp[]` table directly (useful for multi-GPU runtime dispatch binaries that select the GPU backend at runtime!).
   - `emit <name> as adreno_a7xx` invokes the exact same compact lowering routine already written and contract-verified in `std/gpu/adreno/ir3.asm` (~2.7 KiB of AArch64 code!), keeping `kyogre-selfhost` well under 210 KiB with 3-stage bootstrap fixed-point parity (`s1 == s2 == s3`).
   - Subsequent backends (`amd_rdna3`, `intel_xe`, `spirv10`) plug into the identical `ShaderIr -> target_bytes` table without touching the frontend grammar.
