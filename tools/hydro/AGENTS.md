# Hydro — Agent Guide

Inherits root `AGENTS.md`. Applies to `tools/hydro/` compiler development and all `.hydro` sources and tests (including `tests/hydro/`).

## Writing `.hydro` Programs & Tests
- **Strict typing:** No implicit conversions or truthiness — `if`/`while` require `bool`, casts require explicit `as`, and bitwise ops combined with comparisons must be parenthesized.
- **Pointers & arrays:** No array-to-pointer decay and no `[]T` slices — pass `&arr[0]` and explicit `(ptr, len)`. Statements cannot begin with `(`: bind cast pointers before indexing on the LHS (`local arr = p as *u32; arr[i] = v`, not `(p as *u32)[i] = v`).
- **Calls & returns:** Internal Hydro functions support >6 params via the portable `frame.xargs` stack pack (args 0..4 in GP regs + arg5 pack pointer); C ABI (`export "c"` / `extern "c"`) and hand-written `.asm` FFI remain capped at 6 GP args (Hydro-generated `.asm` modules carrying `// @hydro-tool ` provenance are recognized as xargs-capable). Pass aggregates (`struct` / `[N]T`) by `*T` or `*const T`. `inline function` gets a 4x auto-inline budget; `noinline function` never inlines. Functions return 0–2 scalar/pointer/enum values (`local v, _ = f(...)` — cannot silently drop a 2nd return, and cannot directly `return f(...)` for 2-value returns — bind `local a, b = f(...); return a, b`); `export "c"` and `extern "c"` are limited to 0–1 return.
- **Modules & layout:** Unexported items are private, and exported signatures cannot mention private types. Put code in `region text ... end` and keep top-level `module_version M, m, p` outside any `region`. When importing compiled `.hydro` `.asm` modules, compile dependencies first and `emit` both `mod.text` and (when string literals exist) `mod.rodata` in the executable root `.asm`.
- **Semantics:** Integer `/` and `%` never trap (`x/0 == 0`, `INT_MIN/-1 == INT_MIN`); `const` `/` and `%` are unsigned 64-bit. Structs default to `layout=c`; use `struct Name, packed` for byte-packed layout.
- **Implemented surface** (do not trust older status banners in `docs/hydro-*.md` or `tools/hydro/README.md`):
  - CPU scalars + `f32`/`f64`, fixed SIMD vectors & swizzles (`f32x2..4`, `i32x2..4`, `u32x2..4`, `.xyzw`/`.rgba`/`0`/`1`, `dot`/`min`/`max`/`clamp`), `*T`/`*const T`/`[N]T`, `struct` (incl. `packed`), `union` (offset-0 overlapping fields, single-field zero-rest literals), `enum` + `match`/`when`, `type` aliases, `namespace`, `:method`, `const if`/`const for`, variable shifts, `defer` (LIFO zero-heap on block exit/`return`/`break`/`continue`), typed function pointers (`function(T1, T2): R` / `function(a: T1): R` via `invoke_ind` + `callback` contracts), `pin` global register declarations (`pin rt: *T @ sysv_x64:r15, ...`).
  - Systems intrinsics (`bswap*`/`clz*`/`ctz*`/`popcnt*`/`mmio_*`/`fence_*`/`atomic_*`), `asm portable (...)`, direct `.hydro` & `.asm` (`// hydro:`) imports (inspect `.asm` FFI signatures instantly via `./sapphire api <mod.asm>`).
  - `shader compute`, `shader vertex`, `shader fragment`, `texture <name>: texture2d @ <slot>`, `input`/`output` stage bindings (`in_pos`/`in_col`/`in_uv`/`instance_id`/`prim_id`/`varyings`/`clip_pos`/`mrt0..3`), `mrt <slot>, <fmt>`, `sample2d`, `bary`/`bary_last`, `ddx`/`ddy`, and automatic fragment `bary_last` across `gpu.target`, AMD, Adreno, Apple MSL, DXIL, Intel, NVIDIA, SPIR-V, and `shader_ir`.

## Compiler Invariants (`tools/hydro/*.asm`)
- **Module map:** Entry/OS: `hydro.asm` (ELF64/Mach-O root), `hydro_exe.asm` + `os_ruby.asm` (capability-sandboxed `--emit exe`), `spine.asm`, `sys.asm`, `main.asm`. Pipeline: `defs.asm`, `lexer.asm`, `parser.asm`, `sema.asm`, `interop.asm`, `shader.asm`, `fmt.asm`, `emit.asm`.
- **Pin & ABI rules:** `state` is pinned in `abi.s5` (never clobber); also preserve syscall-number regs (`x8` on `aapcs64`, `x16` on `darwin_a64`) across `sys.*` helpers whose contracts omit `abi.syscall_clobbers`. Internal routines use at most `abi.s0..abi.s4` with `stack_net 0`.
- **OS seam parity:** Mirror any new `sys.*` helper in both `sys.asm` and `os_ruby.asm` so `hydro_exe.asm` builds cleanly.
- **Paged tables:** `State.nodes`, `State.types`, and `State.syms` are 2-level paged directories — never index them as flat arrays.
- **Clobber & peephole safety:** Propagate `SFLG_WIDE_CLOBBERS` and `NFLG_USES_FP` transitively (`extern "c"`, wide `.asm` contracts, `popcnt*`, wide `asm portable`). In `emit.asm` peepholes on `sysv_x64`, guard `rdx` (`div`/`mod`) and `rcx` (variable shifts).
- **Pruning:** Do not pass `--prune` on `hydro.asm` unless `spine.asm` header labels are explicitly rooted.
- **Determinism:** `hydro_x64` and `hydro_a64` must emit byte-identical `.asm` (with `--reproducible`, `@hydro-tool` provenance uses a canonical digest; without it, only the `// @hydro-tool ` hash line differs). Never emit host paths, timestamps, or pointers.

## Build & Verification
- Build & compile: `make hydro`, then `./hydro compile <in.hydro|-> -o <out.asm> [-MF <depfile>] [-MT <target>]...` (repeat `-MT` accumulates space-separated Make targets; add `--reproducible` for host-independent provenance).
- Introspect & check: `./hydro api <in.hydro|-> [--filter <q>] [--json]` (typed structs/sizes/enums/functions/consts) and `./hydro check <in.hydro|-> [--json]`.
- Contracts: `make advise-hydro` (verifies `aapcs64`, `sysv_x64`, and `darwin_a64`).
- Tests: `make test-hydro` runs only `tests/hydro/run.sh`. For full coverage, run `make check` or `for t in tests/hydro/test_*.sh tests/test_hydro_prov.sh tests/test_std_hydro_ffi_surface.sh; do bash "$t"; done`.
