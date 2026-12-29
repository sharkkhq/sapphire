---
name: hydro
description: Write, type-check, and compile Hydro systems language programs (`.hydro`) and GPU shaders to contract-proven portable Sapphire assembly using `hydro`. Use when authoring or debugging `.hydro` files, Hydro-to-`.asm` FFI, or `tools/hydro/`.
---

# Hydro Language (`hydro`)

Explicit systems language compiling to deterministic, contract-annotated portable Sapphire `.asm` across all 6 ABIs.

## Core CLI Workflows (`hydro --help`)

```bash
hydro api     <in.hydro|-> [--filter <q>] [--json] [-I <dir>] [-S <dir>]
hydro check   <in.hydro|-> [--json] [-t portable|sysv_x64|aapcs64|darwin_a64|darwin_x64|win64_x64|win64_a64] [-I <dir>] [-S <dir>]
hydro compile <in.hydro|-> -o <out.asm> [--reproducible] [-t <target>] [-I <dir>] [-S <dir>]
hydro build   <in.hydro> [-t sysv_x64|aapcs64] [--opt none|safe|max] [-g <out.defogger>] -o <out>

# Verify contracts & inspect .asm FFI signatures (never generate adjacent .asm companions)
sapphire inspect api --search <sym>                             # query std/ FFI signatures
sapphire check --profile strict -t sysv_x64,aapcs64 --json app.hydro
hydro compile app.hydro -o /tmp/app.asm && sapphire check --profile strict -t sysv_x64,aapcs64 /tmp/app.asm
```

## Implemented Language Surface
- **Types:** `u8..u64`, `i8..i64`, `usize`, `isize`, `bool`, `f32`, `f64`, SIMD vectors (`f32x2..4`, `i32x2..4`, `u32x2..4`, `u8x16`/`u8x32` with `.xyzw`/`.rgba`/`0`/`1` swizzles & `dot`/`min`/`max`/`clamp`), `*T`, `*const T`, `[N]T`, `struct` (`layout=c` default, or `packed`), `union`, `enum` + `match`/`when`, `type`, typed fn ptrs (`function(T1, T2): R`).
- **Control & systems:** `if`/`elseif`/`else`, `while`, `for i in a ..< b do`, `defer` (LIFO zero-heap), `const if`/`for`, `const assert`, `namespace`, `:method`, `pin rt: *T @ sysv_x64:r15, aapcs64:x28`, intrinsics (`bswap*`/`clz*`/`ctz*`/`popcnt*`/`mmio_*`/`fence_*`/`atomic_*`), `asm portable (...)`, direct `.hydro` & `.asm` (`// hydro:`) imports.
- **GPU Shaders:** `shader compute|vertex|fragment`, `texture <name>: texture2d @ <slot>`, stage I/O (`in_pos`/`in_col`/`in_uv`/`instance_id`/`prim_id`/`varyings`/`clip_pos`/`mrt0..3`), `mrt`, `sample2d`, `bary`/`bary_last`, `ddx`/`ddy`.

## Bifrost Scenes
- Import `std/bifrost/scene.hydro` and `std/bifrost/ergo_setup.hydro` (see `examples/gpu/bifrost_three_demo.hydro`, `docs/bifrost.md`).
- Keep zeroed `RendererSetup` at a stable address; check `:open`, `renderer:render`, `:close`; emit `runtime` in host; omit window/presenter for offscreen rendering.
- In Ergo texture descriptors, `0` selects auto filtering; pass `ergo.NEAREST_FILTER` for explicit nearest (not Core's zero-valued `bt.FILTER_NEAREST`).
- Custom materials: pass caller-owned `SetupDesc.pipelines`/`pipeline_count` and keep immutable `ShaderPair` + code alive through close. `tex_load_memory` / `pack_load_tex` require codec scratch (+ staging if pitch/tiling/conversion differs). `ui_atlas_batch`/`ui_tilemap`/`ui_polyline`/`ui_bezier` cover ordered 2D; `ergo.anim` covers particles; `shadow_record` + slot-1 R32F + `MAT_FLG_SHADOW_MAP` on `standard_multilight_fs` for spot shadows; `node_set_instance_map` + `standard_inst_vs` for instancing.

## Critical Footguns
1. **Strict typing:** `if`/`while` require `bool`; casts need explicit `as`; parenthesize bitwise ops mixed with comparisons (`(x & 1) ~= 0`).
2. **No array decay, slices, or `(`-leading LHS:** Pass `&arr[0]` + `(ptr, len)`. Bind cast pointers before LHS indexing (`local arr = p as *u32; arr[i] = v`).
3. **Calls & returns:** Internal fns support >6 params (`frame.xargs`); `export "c"`/`extern "c"` and typed callbacks accept up to 7 GP args; hand-written `.asm` FFI caps at 6 GP args (4 direct on `win64_x64`). Pass aggregates by `*T`/`*const T`. Returns: 0–2 scalars/ptrs/enums (`local v, _ = f(...)`; 2-return forwarding requires `local a, b = f(...); return a, b`); C ABI allows 0–1 return.
4. **Visibility & layout:** Unexported items are private; exported signatures cannot reference private types. Put code in `region text ... end`, keep `module_version M, m, p` top-level, and `emit` `mod.text` (+ `mod.rodata` if strings exist) in root `.asm`.
5. **Division:** Integer `/` and `%` never trap (`x/0 == 0`, `INT_MIN/-1 == INT_MIN`); `const` `/` and `%` are unsigned 64-bit.

## Success Criteria
- `hydro check` exits `0` with no errors.
- Compiled `.asm` passes `sapphire check --profile strict -t sysv_x64,aapcs64` and `hydro build` (or `sapphire build`) succeeds.
