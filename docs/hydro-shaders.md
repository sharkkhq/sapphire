# Hydro Shader Language — Specification

> **Status:** Design specification (**not yet implemented** in `./hydro`). The CPU Tier-0 Hydro compiler is implemented and tested in [`tools/hydro/`](../tools/hydro/README.md) (`make hydro`, `make test-hydro`), and Sapphire's underlying `ShaderIrOp` assembler and GPU backends (`std/gpu/shader_ir.asm`, `adreno_a7xx`, `amd_rdna2/3`, `spirv10`) are already implemented; native `.hydro` `shader ... end` and `emit` lowering are planned for a later phase.  
> **Companion Docs:** [`hydro-language.md`](hydro-language.md) (unified Hydro spec), [`hydro-vs-assembly.md`](hydro-vs-assembly.md) (CPU/GPU application comparisons), [`hydro-complexity-audit.md`](hydro-complexity-audit.md) (complexity triage & Before/After audit), [`portable-gpu-shaders.md`](portable-gpu-shaders.md) (existing Sapphire `shader` assembly & `ShaderIrOp` backend matrix).  
> **Inspiration & Review:** Inspired by the leanest GPU-first ergonomic ideas from **Shokado / Bento** (`shokado.org`), tuned to Hydro's bare-metal + Lua aesthetic and mapped directly onto Sapphire's existing 70-opcode `ShaderIrOp` (`std/gpu/shader_ir.asm`). Concepts rubber-ducked against **GPT-6.2 Sol** and **Gemini 4 Neon**.

---

## 1. Thesis: One Language, Explicit GPU Execution Domain

Sapphire already has a silicon-proven, backend-agnostic GPU IR (`std/gpu/shader_ir.asm`: fixed 8-byte `ShaderIrOp` structs with 70 opcodes) that lowers natively — with zero external drivers or shader compilers — to **Qualcomm Adreno A7xx `ir3`**, **AMD RDNA 2/3**, and **SPIR-V 1.0**.

Rather than bolting a separate shader language onto the side (or transpiling GLSL externally via `tools/glsl2sapphire.py`), **Hydro Shaders are the GPU execution domain of Hydro itself** (see the five unified-stack principles and Domain Capability Matrix in [`hydro-language.md`](hydro-language.md#owning-the-entire-stack-five-core-principles)):

1. **Same types, expressions, and control flow:** `bool`, `u32`, `i32`, `f32`, `u32x2..4`, `i32x2..4`, `f32x2..4`, `.rgb1`/`.x0z` swizzles, `if`/`elseif`/`else`, `while`, `for ..<`, `match`/`when`, `const if`, and bounded `const for` work identically across CPU and GPU wherever hardware supports them.
2. **Verified shared struct layouts:** Host CPU code, GPU `uniform` slots, and GPU `buffer` views share one `struct` declaration with 4-byte scalar-aligned vectors and automatic zero-padding verification.
3. **One `function` spelling across CPU and GPU:** Reachable value-only helpers called from a `shader` are inlined into `ShaderIrOp` and checked against GPU legality; helpers using GPU-only ops (`ddx`, `sample2d`, `barrier`) fail cleanly if called from CPU.
4. **No hidden abstractions, no silent spills, no fake-homogeneous runtime:** Vectors scalarize purely at compile time onto portable IR virtual registers `v0..v31` (Adreno) / `v0..v127` (RDNA/SPIR-V), `max_vregs=N` enforces portable IR register budgets (distinct from backend hardware register allocation, reported separately in `emit` metadata), `emit` compiles AOT into static bytes, and every upload, dispatch, barrier, fence wait, and cache flush remains explicit.
5. **Raw escape hatch via `.asm` import:** Hand-allocated `v0..v31` Sapphire shaders remain in `.asm` modules and import into Hydro with the exact same emitted artifact metadata (`k_xor.SIZE`, `FULLREGS`, `USER_CBASE`, etc.).

---

## 2. Stage Declarations, Bindings & Host Sharing

A Hydro shader uses an explicit declaration header followed by a Lua-style imperative body. Compile-time specialization parameters live directly in the shader's parameter list (a shader can never be called at runtime, so there is no competing meaning):

```lua
// Shared between host Hydro driver and GPU shader: zero layout drift
struct PondParams
    pitch_px:  u32
    frequency: f32
    phase:     f32
    exposure:  f32
end
const assert(sizeof(PondParams) == 16)

shader compute pond(edge_aa: bool = false), local=(8, 8, 1), max_vregs=16
    uniform p: PondParams @ 0
    buffer writeonly dst: [u32] @ 0

    // shader body ...
end
```

### 2.1 Resource & Stage Binding Clauses

`@` binds a declaration to a hardware slot in its resource namespace (`buf0..3`, `u0..63`, `tex0..3`) or to a fixed stage semantic. Binding introducers (`uniform`, `buffer`, `texture`, `shared`, `input`, `output`) and header modifiers (`local=`, `max_vregs=`, `fast_fma`) are contextual to the shader header:

| Stage | Declaration Form | Lowering to `ShaderIr` |
|---|---|---|
| All | `shader <stage> name(param: T = default), ...` | Compile-time specialization parameters supplied at `emit`. |
| All | `max_vregs=N` (header clause) | Compile-time assertion that the lowered `ShaderIrOp` stream never references a portable virtual register `v >= N` (distinct from native backend hardware register consumption; see §5.1 & §5.3). |
| All | `uniform name: T @ slot` | Maps fields to scalar uniform slots `u[slot + offsetof(T, f)/4]` (`SH_OP_MOV_UNIFORM`). |
| All | `buffer [readonly\|writeonly] name: [T] @ slot` | Typed record/word view over `buf0..3` (`SH_OP_LOAD_U32`, `SH_OP_STORE_U32`, `SH_OP_ATOMIC_ADD_U32`). Not a CPU slice; carries no length. |
| All | `texture name: texture2d @ slot` | Binds `tex0..3` (`SH_OP_SAMPLE_TEX2D`). |
| Compute | `local=(lx, ly, lz)` (header clause) | Workgroup size (`ShaderIr.local_x/y/z`). |
| Compute | `shared name: [N]u32` (or `[N]f32`) | Workgroup LDS up to 32 KiB (`SH_OP_SHARED_BYTES`, `LOAD_SHARED_U32`/`STORE_SHARED_U32`). No implicit zeroing or barrier. |
| Vertex | `input pos: f32x4 @ in_pos`, `@ in_col`, `@ in_uv`, `@ instance_id` | Hardware VS attribute inputs (`SH_SYS_IN_*`, `SH_SYS_INSTANCE_ID`). |
| Vertex | `input record: u32 @ vertex_index` | Effective vertex record (`SH_SYS_VERTEX_INDEX`), not the invocation number. |
| Vertex | `output clip: f32x4 @ clip_pos` | Fixed clip-position export (`v4..v7`). |
| Vertex / Frag | `output/input link: VaryStruct @ varyings` | Shared varying struct (up to 3 vec4 locations = `v8..v19`; fragment emits `BARY_F` prologue automatically). |
| Fragment | `output color: f32x4 @ mrt0` | Fixed MRT0 RGBA export (`v0..v3`). |

#### Effective vertex index

`vertex_index` is a vertex-only `u32` input. Use it directly with a parallel storage stream, for example `buffer readonly weights: [f32] @ 0` and `local weight: f32 = weights[record]`. No extra attribute, varying, or float conversion is needed, even above 2^24.

- Sequential draw: invocation `i` fetches `first_vertex + i`.
- Indexed draw: `first_index` selects the starting **element** in the index buffer. The result is `indices[first_index + i]` plus the signed base vertex (`Draw.vertex_offset` where supported), not plus `first_index` or `first_vertex`. With a skipped prefix and `[2, 0, 2, 1]`, both references to `2` select record `2` (record `3` with base `+1`). The same records are selected in every instance.

Bifrost CPU and AMD direct draws support both offsets. Adreno rejects unsupported nonzero bases. The headless and Vulkan RHI draw wrappers support sequential draws only. SPIR-V uses `VertexIndex`, MSL uses `[[vertex_id]]`, and SM80 loads the vertex ID attribute. Intel EU, DXIL and legacy NVIDIA SM30/35/50 reject this input rather than synthesizing a sequential ID.

### 2.2 Verified Shared Struct Layouts (4-Byte Scalar-Aligned Vectors, Zero `std140` Traps)

To guarantee byte-for-byte identity between CPU `layout=c` and Sapphire's dword-addressed `ShaderIrOp` (`LOAD_U32`, `STORE_U32`, `MOV_UNIFORM`) without GLSL's `std140` 16-byte `vec3` padding traps:
- All nine 32-bit vector types (`f32x2/3/4`, `u32x2/3/4`, `i32x2/3/4`) have **size `4 * lanes` (8/12/16 bytes)** and **alignment `4` bytes** (contiguous scalar lane aggregates, array stride `== sizeof`).
- For example, `struct PondParams { pitch_px: u32, pos: f32x3, phase: f32 }` has exact offsets **`0 / 4 / 16`**, **`sizeof(PondParams) == 20`**, **`alignof(PondParams) == 4`**, zero padding bytes, and occupies 5 consecutive uniform dwords (`u[base + 0..4]`).
- **Automatic binding verification:** Every `uniform` and `buffer` struct binding is recursively verified at compile time to contain only 32-bit leaves (`u32`, `i32`, `f32`, `u32x2..4`, `i32x2..4`, `f32x2..4`, nested valid structs, and fixed arrays `[N]T`), `sizeof(T) % 4 == 0`, and **zero implicit padding bytes**. Pointers, `usize`, `u64`, and sub-word `u8`/`u16` fields are rejected (use `u32` + explicit mask/shift helpers or `pack_f16`/`unpack_f16`).
- **Assembler double-check:** Hydro emits Sapphire `assert Name.SIZE == ...` and field-offset assertions into the generated `.asm`, alongside any user-written `const assert(sizeof(PondParams) == 20)` checks.
- `verts[i].pos.y` lowers directly to byte offset `i * sizeof(Vertex) + offsetof(Vertex, pos) + 4` for `SH_OP_LOAD_U32`.
- `u.pos.y` lowers directly to scalar uniform slot `base + (offsetof(PondParams, pos) + 4) / 4` for `SH_OP_MOV_UNIFORM`.

### 2.3 Shared Vertex -> Fragment Linkage & Automatic `bary_last`

Inspired by Bento's shared varying structs (without inheritance):

```lua
struct QuadLink
    uv:     f32x2    // location 0, lanes xy (v8..v9)
    normal: f32x3    // location 1, lanes xyz (v12..v14)
end

shader vertex quad_vs
    uniform mvp: [16]f32 @ 0
    input pos: f32x3 @ in_pos
    input uv:  f32x2 @ in_uv
    output clip: f32x4 @ clip_pos
    output link: QuadLink @ varyings

    clip = mul_mat4_vec4(mvp, pos.xyz1)
    link.uv = uv
    link.normal = f32x3(0.0, 0.0, 1.0)
end

shader fragment quad_fs
    texture albedo: texture2d @ 0
    input link: QuadLink @ varyings
    output color: f32x4 @ mrt0

    local tex = sample2d(albedo, link.uv)
    color = tex.rgb1
end
```

- **Definite output assignment:** Every exit path of a vertex shader must assign `clip` and all declared varying fields; every fragment shader must assign `color`.
- **Automatic `bary_last`:** The fragment lowerer emits `SH_OP_BARY_F` in a straight-line prologue for only the varying lanes actually read by the fragment body, automatically setting the hardware `bary_last` (`ei=1`) bit on the final read (avoiding Adreno's hardware fault if a barycentric read occurs after `bary_last`).

---

## 3. Types, Vectors, Swizzles & Bit Patterns

### 3.1 Shader Value Types

| Kind | Types | Notes |
|---|---|---|
| Scalars | `bool`, `u32`, `i32`, `f32` | Exact 32-bit lane widths matching `ShaderIrOp`. |
| Vectors | `f32x2`, `f32x3`, `f32x4`, `u32x2..4`, `i32x2..4` | Compile-time lane bundles; arithmetic is lane-wise (`v * 2.0` broadcasts scalar). |

- **No implicit `int` <-> `float` conversion:** Numeric literals adapt to context (`0.5` -> `f32`, `4` -> `u32`/`i32`), but converting variables always requires explicit `as` (`x as f32` -> `SH_OP_U32_TO_F32` / `SH_OP_S32_TO_F32`; `f as u32` -> `SH_OP_F32_TO_U32`).
- **Constructors flatten subvectors:** `f32x4(rgb, 1.0)` and `f32x4(uv, 0.0, 1.0)` construct lanes directly with zero extra moves.

### 3.2 Swizzles with `0` and `1` Literal Lanes (Inspired by Bento)

- Select 1–4 lanes from `xyzw` or `rgba` (no mixing sets in one swizzle), optionally including literal `0` or `1`:
  - `rgb.rgb1` -> `(rgb.r, rgb.g, rgb.b, 1.0)`
  - `normal.x0z` -> `(normal.x, 0.0, normal.z)`
  - `uv.yx` -> `(uv.y, uv.x)`
- Read-only swizzles are **zero-cost compile-time lane permutations** until an instruction actually consumes a literal `0`/`1`.
- Write-masks without repeats or constants are allowed on local vectors: `p.xy = uv`.
- No dynamic vector lane indexing (`v[i]`) or address-taking (`&v`) in v0.

### 3.3 Packing Helpers & `f16` Packing

Integer pixel/attribute packing uses ordinary shared `function`s (shifts, masks, ORs) — zero extra grammar, bit-identical across CPU and GPU:

```lua
function rgba8(r: u32, g: u32, b: u32, a: u32): u32
    return (r & 0xff) | ((g & 0xff) << 8) | ((b & 0xff) << 16) | ((a & 0xff) << 24)
end
```

Half-float packing maps 1:1 to Sapphire's existing IR opcodes:
- `pack_f16(a, b)` -> `SH_OP_PACK_F16`
- `local lo, hi = unpack_f16(word)` -> `SH_OP_F16_LO_TO_F32` + `SH_OP_F16_HI_TO_F32`

---

## 4. Control Flow, Shared Functions, Specialization & Uniformity

### 4.1 Structured Control Flow & Reachable Function Inlining

- **Same structured control flow as CPU Hydro:** `if ... then ... elseif ... else ... end`, `while ... do ... end`, `for i in lo ..< hi do ... end`, and `match ... when ... then ... else ... end`. All lower directly to `SH_OP_IF`/`ELSE`/`ENDIF` and `SH_OP_WHILE_BEGIN`/`WHILE_COND`/`WHILE_END`, counting nesting against `SH_CF_MAX_DEPTH = 32` and applying divergence checks inside every arm. (`break`/`continue` are rejected on GPU in v0 until structured-IR lowering and divergence rules are specified.)
- **One `function` spelling for both shared and GPU-only helpers:** Reachable `function`s called from a `shader` are specialized, pruned (`const if`), always inlined into `ShaderIrOp` (evaluating each argument once), and checked for non-recursion, no CPU pointers/globals/asm, and stage/target/uniformity legality:

```lua
// Shared across GPU compute kernel AND host CPU bit-exact verification:
function xor_pixel(x: u32, y: u32): u32
    return (x & 0xff) | ((y & 0xff) << 8) | (((x ^ y) & 0xff) << 16) | 0xff000000
end

// Float helper (GPU-callable in v0; CPU-callable once v1 CPU f32 lands):
function hash21(p: f32x2): f32
    local q = fract(p * f32x2(0.1031, 0.11369))
    local d = dot(q, q.yx + 33.33)
    return fract((q.x + d) * (q.y + d))
end
```

  If a helper uses GPU-only ops (`ddx`, `ddy`, `sample2d`, `barrier`), calling it from CPU fails cleanly at compile time naming the unsupported op and domain.

### 4.2 Compile-Time Specialization (Shader Header Params, `const if`, `const for`)

Inspired by Bento's uber-shader model, pared down to zero-VM simplicity:

- `const if expr then ... else ... end`: evaluates compile-time expressions over `const`s, `target.*`, and shader header parameters, pruning dead branches completely (including dead `ddx`/`ddy` or `sample2d` ops) *before* target capability checking and register allocation.
- `const for i in 0 ..< N do ... end`: bounded compile-time unrolling, saving hardware `BRANCHSTACK` slots on small filter kernels and raymarch taps.
- **Specialization at `emit`:**

```lua
region shaders
    align 256
    pond_aa:   emit pond(edge_aa = true)  as amd_rdna3
    pond_base: emit pond(edge_aa = false) as spirv10
end
```

  Each `emit` produces its own independent compile-time metadata constants (`pond_aa.SIZE`, `pond_aa.FULLREGS`, `pond_aa.OP_COUNT`, `pond_aa.BRANCHSTACK`, `pond_aa.BUF_CBASE`, `pond_aa.USER_CBASE`, `pond_aa.LOCAL_X/Y/Z`), usable directly in host Hydro code!

### 4.3 Lightweight Static Uniformity Analysis

A compact 2-state monotonic dataflow pass (`uniform` -> `varying`) tracks uniformity across values, assignments, merges, and loops after `const if` specialization and inlining:

- **Initially `uniform` (workgroup-uniform):** literals, `const`s, shader header parameters, `uniform` slots, `wg_id.{x,y,z}`, and pure expressions whose operands are all `uniform`.
- **Initially `varying` (potentially divergent):** `local_id`, `global_id`, `bary` varyings, `in_pos`/`in_col`/`in_uv`/`instance_id`/`vertex_index`, buffer loads, shared loads, atomics, and texture samples.
- **Divergent assignments (control-dependence taint):** Any assignment to a local variable `x` inside a `varying` `if`/`else`/`match`/`while` marks `x` as `varying` at and after the merge point — even if the assigned RHS itself is a constant (e.g., `if global_id.x > 0 then x = 1 end` makes `x` `varying` afterward).
- **Loop-carried fixed point:** For every `while` / `for` loop, uniformity iterates monotonically to a fixed point over all loop-carried variables (converges in at most 2 passes per loop because variables only transition `uniform` -> `varying`). If a variable is assigned a `varying` value or assigned under `varying` control flow anywhere in the loop body, it is treated as `varying` at the loop header, condition, and throughout every iteration.

Enforced rules:
1. **`barrier()`** inside a `varying` `if`/`match`/`while`/`for` (including a loop whose exit condition becomes `varying` via a loop-carried update) -> **compile error** (prevents GPU deadlock/hangs).
2. **`ddx(x)`, `ddy(x)`, `sample2d(tex, uv)`** inside `varying` control flow -> **compile warning** (promoted to error under `--strict`; a `varying` *coordinate* inside `uniform` control flow is legal — divergent *control flow* around quad operations is what corrupts derivatives).
3. **Target/stage capability check at `emit`:** validates whether the target backend actually supports every surviving opcode in that stage (e.g., `spirv10` rejects `ddx`/`ddy` in compute shaders even in uniform control flow, while `amd_rdna3` 8×8 compute accepts it).

---

## 5. Lowering to `ShaderIrOp`: Allocation, Constraints & Fast-Path Ops

### 5.1 Scalarization & Linear-Scan Allocation Over Portable IR `vregs`

```text
Hydro Shader AST
  │  1. Specialize header params / `const if` / `const for` & inline reachable `function`s
  │  2. Fixed-point uniformity check & per-target stage/opcode capability validation
  │  3. Pure compile-time scalarization (`f32x4` -> 4 scalar SSA-ish temps; fold `.rgb1`)
  │  4. Local peephole isel -> Sapphire fast-path `ShaderIrOp`s
  │  5. Backward liveness over structured `if`/`while` + `live_mask` linear scan
  ▼
ShaderIrOp[]  ──►  Existing Sapphire GPU backends (adreno_a7xx / amd_rdna2 / amd_rdna3 / spirv10 / shader_ir)
```

#### Portable IR `vregs` vs. Native Hardware Registers

Hydro explicitly separates two distinct register counts:
- **Portable IR virtual registers (`v0..vN`, constrained by `max_vregs=N`):** Scalar 32-bit slots in the emitted `ShaderIrOp[]` stream. `max_vregs=N` asserts that the final stream references no virtual register `>= vN` (including implicit `sample2d` bundles and fixed stage exports).
- **Final native hardware registers (reported per target at `emit`):** Chosen by each GPU backend when lowering `ShaderIrOp[]`. For example, `adreno_a7xx` maps `v0..v15` to `FULLREGS=6` (with hardware scratch `r5`) and promotes `v16..v31` to `FULLREGS=10` (with scratch `r9`); `amd_rdna2/3` allocates hardware VGPRs/SGPRs plus scratch; `spirv10` emits SSA IDs and leaves final physical register allocation to the downstream Vulkan driver (and therefore cannot report native hardware registers).

#### Allocation & Hardware Constraints Handled Deterministically
1. **Low-tier-first allocation:** On `adreno_a7xx`, try allocating within `v0..v15` (so the backend stays in `FULLREGS=6`) first; retry with `v0..v31` (`FULLREGS=10`) only if needed and no `max_vregs=16` budget forbids it. Never hold uniforms or constants in vregs across long live ranges when re-reading `uK` or using immediate ALU forms is cheaper.
2. **Contiguous 4-lane `sample2d` window:** `SH_OP_SAMPLE_TEX2D` writes `vN..vN+3`. The allocator scans the 128-bit `live_mask` for the lowest free 4-bit contiguous run `(live_mask >> N) & 0xF == 0`, then immediately frees any unread channel (e.g. `.a`) on the very next instruction.
3. **Fixed stage exports & Adreno `in_col` alias:**
   - Stage outputs (`v0..v3` MRT0, `v4..v7` clip pos, `v8..v19` varyings) are **not** reserved across the entire shader; they are precolored at the epilogue using the same parallel-copy scheduler as CPU Hydro.
   - On `adreno_a7xx`, vertex `in_col` physically aliases `v0..v3`; the allocator models `in_col` as precolored live-ins at entry so no temporary can clobber `v0..v3` until after `in_col`'s last read.
4. **No silent spills:** If allocation exceeds `max_vregs` or the target IR ceiling (`32` vregs on Adreno, `128` on RDNA/SPIR-V), compilation fails with the exact source line of peak pressure and the list of live scalar variables.

### 5.2 Fast-Path Opcode Selection & Honest FP Policy

A compact bottom-up peephole pass maps directly onto Sapphire's hardware-tuned `ShaderIrOp`s:

| Hydro Shader Source | Lowered `ShaderIrOp` | Notes |
|---|---|---|
| `x + K`, `x - K`, `K - x`, `x * K` | `FADD_IMM`, `FSUB_IMM`, `FRSUB_IMM`, `FMUL_IMM` | 1-instruction VOP2 literal/inline op on RDNA 2/3. |
| `min(x, K)`, `max(x, K)` | `FMIN_IMM`, `FMAX_IMM` | Direct immediate clamp. |
| `fma(a, b, c)` / `fnma(a, b, c)` | `FMA` / `FNMA` (or `FMAMK`/`FMAAK` with literals) | Note: for register `FMA`/`FNMA`, `ShaderIrOp.imm32` encodes the 3rd vreg index. On `spirv10`, `FMAMK`/`FMAAK` materialize the literal and emit `FMA` when strict FMA is requested. |
| `a / b` (`f32`) | `FRCP` + `FMUL` | **Reciprocal-multiply approximation (`a * rcp(b)`)** — see FP policy below. |
| `sin_turn(x)` / `cos_turn(x)` | `FSIN_TURN` / `FCOS_TURN` | Explicit turns (`1.0` = `2π`); never guessed by matching `6.2831853`. |
| `sin(x)` / `cos(x)` / `exp2(x)` / `log2(x)` | `FSIN` / `FCOS` / `FEXP2` / `FLOG2` | Hardware SFU transcendentals. |
| `rcp(x)` / `rsqrt(x)` / `sqrt(x)` / `floor(x)` / `fract(x)` | `FRCP` / `FRSQ` / `FSQRT` / `FFLOOR` / `FFRACT` | 1:1 IR opcodes. |
| `select(cond, a, b)` | `CMP` + `SELECT` | Eager branchless select (evaluates both `a` and `b`). |
| `ddx(x)` / `ddy(x)` | `DDX` / `DDY` | Coarse 2×2 pixel-quad / 8×8 compute derivatives. |
| `pack_f16(a, b)` / `unpack_f16(w)` | `PACK_F16` / `F16_LO_TO_F32` + `F16_HI_TO_F32` | 1:1 binary16 packing. |

#### Floating-Point Semantics (Explicit Contraction & Division Policy)
- **No implicit FMA contraction by default:** `a * b + c` remains separate `FMUL` + `FADD` unless the author explicitly calls `fma(a, b, c)` / `fnma(a, b, c)` or opts in via `fast_fma` in the shader header (which allows single-use `a * b + c` / `c - a * b` contraction, while granting **no** reassociation and **no** NaN/signed-zero/denormal UB assumptions).
- **Floating-point division (`a / b`) is reciprocal-multiply (`a * rcp(b)`):** Because `ShaderIrOp` provides `SH_OP_FRCP` and no IEEE-754 correctly-rounded `fdiv` instruction, `a / b` on GPU lowers deterministically to `FMUL(a, FRCP(b))`. This is an **approximate SFU operation** with target-dependent ULP error and edge-case differences (e.g., very large denominators whose reciprocal underflows to `0.0`, or `inf`/`0.0` edge cases) — never IEEE-754 0.5-ULP division. (When constant divisors are known at compile time, `a / K` folds to `FMUL_IMM(a, 1.0 / K)`.)
- **Target FP quirks:** GPUs may flush subnormals to zero and differ on NaN payloads and SFU ULP bounds across `adreno_a7xx`, `amd_rdna2/3`, and `spirv10`.

### 5.3 Per-Variant Diagnostics (`--shader-stats` / `--map`)

For every emitted shader variant, Hydro reports portable IR footprint and native backend footprint separately:
- **Portable IR (`ShaderIrOp`):** Peak simultaneously live scalar lanes, highest referenced portable `vN` (checked against `max_vregs`), source line forcing peak `vN`, and exact `ShaderIrOp` count (including copies, structured CF markers, and `END`).
- **Native backend (`emit` metadata):** Target native code bytes (`.SIZE`), backend instruction units (`.INSTRLEN`), native hardware register count where known (e.g. Adreno `.FULLREGS` = `6` vs `10`; omitted/N/A for `spirv10`), `.BRANCHSTACK`, and `.SHARED_BYTES`.

### 5.4 Explicit Execution, Synchronization & Memory Transfers

Hydro never hides the CPU↔GPU hardware boundary:
- `emit` is strictly **ahead-of-time code generation** into static bytes; a `shader` is never directly callable like a CPU function.
- Host code explicitly allocates/maps GPU memory (`u64` GPU virtual addresses), copies shader binaries and uniform/buffer payloads, records command packets (`CsDispatchDesc` / PM4 / Vulkan / D3D12), orders CPU writes (`dsb sy` / `mfence`), submits work, waits on GPU completion fences, and invalidates host caches before reading GPU results back on CPU.
- Inside a shader, workgroup LDS visibility is strictly explicit via `barrier()`.

---

## 6. Side-by-Side: Raw Sapphire Shader IR vs. Hydro Shader

Compare a realistic procedural water shader with a compile-time derivative anti-aliasing variant (modeled on `examples/gpu/aquarium_shaders/gs_liquids_14_rain_rings_on_a_pond.asm`).

### Raw Sapphire `shader` Assembly (Current)

```asm
shader compute pond_aa, local=(8, 8, 1)
    buffer dst @ 0
    uniform u_pitch @ 0
    uniform u_freq  @ 1
    uniform u_phase @ 2

    v0 = global_id.x
    v1 = global_id.y
    v2 = u_pitch
    v3 = v1 * v2
    v3 = v3 + v0
    v9 = v3 << 2                   // byte offset kept alive in v9

    v0 = u32_to_f32(v0)
    v1 = u32_to_f32(v1)
    v2 = u_freq
    v0 = fmul(v0, v2)
    v1 = fmul(v1, v2)
    v0 = fadd(v0, v1)
    v2 = u_phase
    v0 = fadd(v0, v2)
    v0 = ffract(v0)
    v0 = fsin_turn(v0)             // wave
    v3 = fma(v0, 0x3f000000, 0x3f000000)  // crest = wave * 0.5 + 0.5

    // edge_aa variant (must be duplicated as a second file without edge_aa!)
    v4 = ddx(v0)
    v4 = fabs(v4)
    v5 = ddy(v0)
    v5 = fabs(v5)
    v4 = fadd(v4, v5)
    v4 = fmul(v4, 0x3e800000)      // * 0.25
    v3 = fsub(v3, v4)
    v3 = fmax(v3, 0x00000000)

    // RGB lerp + RGBA8 pack (hand-tracking v3..v8 and hex floats)
    v4 = fma(v3, 0x3e8a3d71, 0x3da3d70a)  // 0.08 + 0.27 * crest
    v5 = fma(v3, 0x3ee66666, 0x3e75c28f)  // 0.24 + 0.45 * crest
    v6 = fma(v3, 0x3f028f5c, 0x3ebd70a4)  // 0.37 + 0.51 * crest
    v4 = fmul(v4, 0x437f0000)
    v5 = fmul(v5, 0x437f0000)
    v6 = fmul(v6, 0x437f0000)
    v4 = f32_to_u32(v4)
    v5 = f32_to_u32(v5)
    v6 = f32_to_u32(v6)
    v4 = v4 & 0xff
    v5 = v5 & 0xff
    v6 = v6 & 0xff
    v5 = v5 << 8
    v6 = v6 << 16
    v4 = v4 | v5
    v4 = v4 | v6
    v4 = v4 | 0xff000000
    store32 dst[v9], v4
    end_shader
end
```

### Hydro Shader (`.hydro`, Single Source for Both Variants + Shared Host Struct)

```lua
struct PondParams
    pitch_px:  u32
    frequency: f32
    phase:     f32
end

function rgba8(r: u32, g: u32, b: u32, a: u32): u32
    return (r & 0xff) | ((g & 0xff) << 8) | ((b & 0xff) << 16) | ((a & 0xff) << 24)
end

shader compute pond(edge_aa: bool = false), local=(8, 8, 1), max_vregs=16, fast_fma
    uniform p: PondParams @ 0
    buffer writeonly dst: [u32] @ 0

    local x = global_id.x
    local y = global_id.y
    local uv = f32x2(x as f32, y as f32) * p.frequency
    local wave = sin_turn(fract(uv.x + uv.y + p.phase))
    local crest = wave * 0.5 + 0.5

    const if edge_aa then
        local w = abs(ddx(wave)) + abs(ddy(wave))
        crest = max(0.0, crest - w * 0.25)
    end

    local rgb = f32x3(0.08, 0.24, 0.37) + f32x3(0.27, 0.45, 0.51) * crest
    local bytes = (clamp(rgb, 0.0, 1.0) * 255.0) as u32x3
    dst[y * p.pitch_px + x] = rgba8(bytes.r, bytes.g, bytes.b, 0xff)
end

region shaders
    align 256
    pond_aa:   emit pond(edge_aa = true)  as amd_rdna3   // 8x8 compute ddx/ddy legal on RDNA3
    pond_base: emit pond(edge_aa = false) as spirv10     // AA pruned; legal on SPIR-V 1.0 compute!
end
```

Notice what happens on lowering:
- **Zero manual `v0..v9` tracking**, **zero IEEE-754 hex floats (`0x3e8a3d71`)**, and **zero copy-pasted shader files** for variants.
- `pond_base` prunes `ddx`/`ddy` before target validation, so it emits cleanly to `spirv10`, while `pond_aa` lowers directly to native RDNA3 `v_sin_f32` / `v_fmamk_f32` / `v_fmaak_f32` / quad derivatives.
- `max_vregs=16` statically proves both variants stay within portable virtual registers `v0..v15` (`peak_vreg <= 9`), while native hardware register footprints (`FULLREGS`, VGPRs/SGPRs) are reported per target at `emit` and fed straight into the host Hydro `CsDispatchDesc` record literal.

---

## 7. What We Stole from Shokado/Bento vs. What We Cut

| Concept | Decision | Rationale |
|---|---|---|
| **Swizzles with `0`/`1` (`rgb.rgb1`, `n.x0z`)** | **Adopted** (GPU/CPU) | Pure compile-time lane routing; zero extra moves and zero parser cost. |
| **Compile-time shader params, `const if`, bounded `const for`** | **Adopted** (GPU/CPU) | Replaces `#ifdef` uber-shader spaghetti without an extra `feature` keyword; integrates directly with Sapphire's `emit`. |
| **Shared varying structs (`QuadLink`)** | **Adopted** (GPU) | Eliminates VS/FS slot drift; enables automatic `bary_last`. |
| **Static uniformity checking (`barrier`, `ddx`/`ddy`, `sample2d`)** | **Adopted** (GPU, ~60–80 LOC) | Catches real GPU hangs and corrupted quad derivatives at compile time. |
| **Inlined helper `function`s** | **Adopted** (Unified) | Single `function` spelling across CPU and GPU; zero GPU call stack. |
| **Bit patterns `<r:8, g:8, b:8, a:8>`** | **Cut in v0** | Angle brackets collide with `>`, `>>`, and `:` in Pratt expression parsing; a 1-line `rgba8` helper works identically across CPU and GPU. *(LL(1)-safe `bits{...}` deferred to v1+ if ever needed.)* |
| **Generics, interfaces/traits, `const fn` VM** | **Cut** | Heavy compiler machinery; unnecessary to express Sapphire's 70-opcode `ShaderIrOp`. |
| **Ambient `with` context parameters** | **Cut** | Explicit `global_id`, `local_id`, `sample2d(tex, uv)`, and `dst[i]` keep hardware resource/address work visible. |
| **Bindless descriptor heaps, ray tracing, mesh shaders** | **Cut** | Not present in `ShaderIrOp`; do not design ahead of the IR. |
