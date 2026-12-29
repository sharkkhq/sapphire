# Hydro Compiler (Pure Portable Sapphire Assembly)

Freestanding, zero-libc compiler for the **Hydro** (`.hydro`) language ([`docs/hydro-language.md`](../../docs/hydro-language.md)), implemented entirely in Sapphire portable CPU assembly (`do`, `pin state @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28`, `frame`, `contract`).
Use `./sapphire build app.hydro` or import a `.hydro` file directly for machine code. The standalone `./hydro compile` command is an explicit text export, not a prerequisite.


## Build & Verify

```bash
make hydro          # Native host build (--target $(HOST_ABI): aapcs64, darwin_a64, or sysv_x64)
make advise-hydro   # Strict contract proofs on BOTH aapcs64 and sysv_x64
make test-hydro     # Lex/parse/check/compile + byte-identical dual-ABI check + native & QEMU execution
make clean-hydro    # Remove ./hydro binary, depfile, and build/hydro
```

## CLI

```bash
./hydro compile <in.hydro> [-o|--output <out.asm>] [-t|--target portable|aapcs64|sysv_x64|darwin_a64] [-MF <depfile>] [--plan <file.json>]
./hydro check   <in.hydro>
./hydro lex     <in.hydro> [-o|--output <out>]
./hydro parse   <in.hydro> [-o|--output <out>]
./hydro --help
```

Omitting `-o`/`--output` writes output to `stdout`. `-t`/`--target` defaults to `portable` (emitting portable Sapphire `.asm` accepted by `sapphire build` on `aapcs64`, `darwin_a64`, and `sysv_x64`).

## Compilation plan

Keep project configuration in `sapphire.toml`. Use `--plan` for a machine-readable JSON record of a successful compile, or `-MF` for Make dependencies. Both can be requested together. A plan requires a named input and `-o`; use UTF-8 paths and distinct files for all outputs.

```sh
./hydro compile main.hydro -t sysv_x64 -o main.asm --plan main.json
```

For a module that imports `types.hydro`, the version 1 record looks like this:

```json
{"version":1,"target":"sysv_x64","root":"main.hydro","output":"main.asm","inputs":["main.hydro","types.hydro"]}
```

`inputs` lists the root first, then active transitive Hydro and assembly inputs in compiler discovery order, once per path. A type-only dependency can appear even if no assembly import survives lowering. This is one compilation, not a topological build order, link plan or cache key. Paths depend on the invocation; use the same working directory and arguments for repeatable output. Use `-S` to pin the standard library path when comparing different compiler installations. Outputs are written in order (assembly, optional depfile, plan), not as an atomic group. A late error can leave earlier outputs or a previous plan on disk. Consume them only on exit status zero.

## Module graphs (native compiler)

```sh
./hydro compile app/main.hydro --graph -t sysv_x64 --plan graph.json
```

`compile --graph` and `build` automatically reuse `.cache/hydro/<target>/<root-hash>/` under the working directory. The hash is BLAKE3 of the normalized source path relative to that directory. Changing the executable name does not move the cache. `compile` defaults to `portable`, so specify the same target as `build` to share artifacts. Use `--plan` to find the generated paths or `--out-dir build/x64` for a fixed location per root and target. In the latter case, import `build/x64/main.asm` from a custom Sapphire root. Each resolved Hydro dependency gets a sibling `<BLAKE3 of root-relative source path>.asm`; handwritten assembly stays in place and is referenced relative to the build directory. No per-library include flags or precompiled Hydro inputs are needed. Placement is still the assembly root's responsibility. `--graph` does not accept `-o` or Make depfiles.

Version 1 `kind: "graph"` JSON lists `target`, `root`, the `manifests` consulted and `modules` in resolver order. Every module has `source`; Hydro modules also have `output` and direct semantic `imports`. These are not necessarily runtime edges. The compiler checks source interfaces even on a warm build. It generates assembly dependency-first. Each `.asm.key` stores BLAKE3 fingerprints for all inputs, code generation and the output artifact. Keys include the compiler binary, target, reproducibility mode, ordered include directories, resolved module paths, source bytes and dependency keys.

In pure Hydro graphs, an imported function body discarded by the parser (for example, a `noinline` body) can change without regenerating caller code. Retained bodies, declarations, source locations after omitted bodies and clobber flags remain part of the transitive interface. On an interface hit, Hydro verifies the cached assembly and rewrites its provenance from current inputs. Graphs with assembly inputs use full dependency keys. `--explain` distinguishes hits, provenance refreshes and misses. Refreshed modules count as reused; `--no-cache` regenerates all entries.

Writers lock the build directory and publish each file by sibling rename, with the plan last. A failure may leave complete dependency outputs or an older plan. Only consume the tree after a successful command. Keep inputs stable while building. Remove the dedicated tree to discard obsolete outputs and records.

## Linux executables

```sh
./hydro build app/main.hydro -o app-cli
./hydro build app/main.hydro --entry tool_main -t sysv_x64 -o tool
```

Repeat `-I <dir>` or `--include <dir>` to pass search roots to both Hydro and Sapphire in order. Ordinary relative imports search beside the importing module (including generated assembly) before those roots. `std/` uses the standard library selected by `-S` or auto-discovery.

`--opt none|safe|max` selects Sapphire's final optimization mode. `-g <path>` writes a Defogger sidecar for the resulting image. Use distinct paths for the binary, sidecar, plan and link report. Failed assembly leaves existing outputs intact.

By default `build` selects `main` in the root source. Use `--entry NAME` to select another exported function with the same signature:

```hydro
region text
	export function main(argc: u64, argv: **const u8, envp: **const u8): i64
		return argc as i64
	end
end
```

The name must be public in the root module, either declared there or explicitly re-exported (for example, `export from "tools" { tool_main }`). An ordinary import does not expose its functions. Switching entries reuses the same compiled modules and regenerates `host.asm` without a forwarding function.

`sysv_x64` and `aapcs64` use `std/host_exe.asm`. The argument and environment arrays are NUL-terminated vectors of pointers into process startup storage, valid for the program's lifetime. `argc` includes the executable name. Linux reports the low eight bits of the returned status to the parent. No C runtime or system linker is needed.

On Linux, `build` defaults to the compiler's native ABI. Use `-t sysv_x64` or `-t aapcs64` to cross-compile. The driver keeps `host.asm`, `main.asm` and library artifacts in the graph cache (use `--out-dir app-cli.hydro-build` for the previous layout). The root uses the selected export for both `host.start_main` and `link app.NAME as image` (including `--prune` and `--link-report FILE`), emits code and constants before page-aligned writable data, then places zero-filled BSS. Hydro invokes `sapphire` next to the compiler or `./sapphire`, forwarding the selected target, standard library, include roots, optimization mode and optional `--prune`, `--link-report` and `-g`. Graph cache options work as for `compile --graph`; Sapphire always assembles the final image. Custom startup and layouts still use `compile` and a handwritten root.

## Layout

| File | Responsibility |
|---|---|
| `hydro.asm` | Root assembly unit (`org 0x400000` / `0x100000000`, includes all modules) |
| `defs.asm` | Frozen `State`, `Token`, `AstNode`, `TypeDesc`, `Sym` structs & constants (0 bytes) |
| `spine.asm` | ELF64 (`aapcs64`/`sysv_x64`) & Mach-O (`darwin_a64` via `std/macho64_exe.asm`) header, `_start`, 64 MiB `mmap` arena init, `pin state` |
| `sys.asm` | Linux & Darwin syscalls, bump allocator, string/slice helpers, single-pass `OutBuf` (`out_cstr`/`out_u64`), diagnostics |
| `lexer.asm` | Full 34-keyword LUT-driven Hydro lexer (256-byte char-class & hex LUTs, zero-frame leaf `lookup_kw`, `//`, `/* ... */`, `[=[...]=]`, ints, exact IEEE-754 decimal floats, chars, strings, ops) |
| `parser.asm` | LL(1) decl/stmt + Pratt expression parser -> flat arena `AstNode[]` |
| `sema.asm` | 2048-bucket FNV-1a hash-chain active scopes, O(locals) `close_scope`, `layout=c` struct sizing/offsets, `enum`, `match`/`when`, `import ... as ...`, `const if`/`const for`, type, const-eval, & definite-init checker |
| `shader.asm` | First-class GPU `shader compute` sema, vreg allocation, helper inlining, and `emit <shader> as <target>` lowering |
| `emit.asm` | Readable Sapphire `.asm` emitter (`struct`, `contract`, `region`, `do`, `frame`, native `match`/`when` codegen, CPU `f32`/`f64`, Tier-1 `abi.s0..s4` promotion) with exact spill sizing, leaf elision, direct branches, and simple RHS fast paths |
| `main.asm` | CLI argument parsing and driver orchestration |
| `build.mk` | Make rules for `hydro`, `advise-hydro`, `test-hydro`, and `clean-hydro` |

## Implemented Today vs. Planned

- **Implemented & tested (`tests/hydro/run.sh`):**
  - Full 34-keyword lexer (`tests/hydro/fixtures/lex_all.hydro`) and negative diagnostic checks (`neg_*.hydro`).
  - Top-level `const`, `const assert(...)`, `const if`, bounded `const for`, `enum` + context-inferred `.Variant`, `struct` (`layout=c`), `import ... as ...`, `region`, `function`, `T.method` / `x:method`, `export "c" function`, `extern "c"|"asm" function`, and raw `asm [=[ ... ]=]`.
  - Scalar primitives (`bool`, `u8..u64`, `i8..i64`, `usize`, `isize`, full CPU `f32`/`f64` arithmetic), pointers (`*T`, `*const T`), fixed arrays (`[N]T`), record literals (`{ ..., ..0 }`), `sizeof`/`alignof`/`offsetof`, `&x`, `p.*`, single-level `p.field` auto-deref, `p[i]`, explicit `as` casts, short-circuit `and`/`or`, signed/unsigned comparisons, compound assignments, `if`/`elseif`/`else`, `match`/`when` (native codegen), `while`, `for i in lo ..< hi`, `break`/`continue`, `return` (0, 1, or 2 values) and 2-value destructuring.
  - First-class GPU compute shaders (`shader compute ... end`, `uniform`/`buffer`/`shared`, `barrier()`, shared CPU/GPU helper inlining, `emit <shader> as gpu.target` inside `region`; `shader_compute.hydro`).
  - Tier-1 callee-saved register promotion (`abi.s0..abi.s4`, `tier1_regalloc.hydro`).
  - Targets all 6 host ABIs (`portable`, `aapcs64`, `sysv_x64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`) + `--emit exe`; byte-identical `.asm` emission from both `hydro_a64` and `hydro_x64`, proven with `sapphire check --contracts` and executed on both `aapcs64` and `sysv_x64` (`e2e_suite.hydro`, `phase1b.hydro`, `float_cf.hydro`, `shader_compute.hydro`, `tier1_regalloc.hydro`, `regressions.hydro`).
- **Specified for upcoming phases ([`docs/hydro-language.md`](../../docs/hydro-language.md), [`docs/hydro-shaders.md`](../../docs/hydro-shaders.md)):**
  - `pin` declarations, fixed 32-bit vectors (`u32x2..4`, `i32x2..4`, `f32x2..4`) + swizzles, `shader vertex`/`fragment` lowering, and v1 features (`defer`, function pointers, `union`).
