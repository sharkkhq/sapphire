# Hydro Compiler (Pure Portable Kyogre Assembly)

Freestanding, zero-libc compiler for the **Hydro** (`.hydro`) language ([`docs/hydro-language.md`](../../docs/hydro-language.md)), implemented entirely in Kyogre portable CPU assembly (`do portable`, `pin state @ sysv_x64:r15, aapcs64:x28`, `frame`, `contract`).

## Build & Verify

```bash
make hydro          # Native host build (--target $(HOST_ABI): aapcs64 or sysv_x64)
make advise-hydro   # Strict contract proofs on BOTH aapcs64 and sysv_x64
make test-hydro     # Lex/parse/check/compile + byte-identical dual-ABI check + native & QEMU execution
make clean-hydro    # Remove ./hydro binary, depfile, and build/hydro
```

## CLI

```bash
./hydro compile <in.hydro> [-o|--output <out.asm>] [-t|--target portable|aapcs64|sysv_x64]
./hydro check   <in.hydro>
./hydro lex     <in.hydro> [-o|--output <out>]
./hydro parse   <in.hydro> [-o|--output <out>]
./hydro --help
```

Omitting `-o`/`--output` writes output to `stdout`. `-t`/`--target` defaults to `portable` (emitting portable Kyogre `.asm` accepted by `kyogre build` on both `aapcs64` and `sysv_x64`).

## Layout

| File | Responsibility |
|---|---|
| `hydro.asm` | Root assembly unit (`org 0x400000`, includes all modules) |
| `defs.asm` | Frozen `State`, `Token`, `AstNode`, `TypeDesc`, `Sym` structs & constants (0 bytes) |
| `spine.asm` | Dual-arch ELF64 header, `_start`, 64 MiB `mmap` arena init, `pin state` |
| `sys.asm` | Linux syscalls, bump allocator, string/slice helpers, single-pass `OutBuf` (`out_cstr`/`out_u64`), diagnostics |
| `lexer.asm` | Full 34-keyword LUT-driven Hydro lexer (256-byte char-class & hex LUTs, zero-frame leaf `lookup_kw`, `--`, `--[[...]]`, `--[=[...]=]`, `[=[...]=]`, ints, chars, strings, ops) |
| `parser.asm` | LL(1) decl/stmt + Pratt expression parser -> flat arena `AstNode[]` |
| `sema.asm` | 2048-bucket FNV-1a hash-chain active scopes, O(locals) `close_scope`, `layout=c` struct sizing/offsets, type, const-eval, & definite-init checker |
| `emit.asm` | Tier-0 readable Kyogre `.asm` emitter (`struct`, `contract`, `do portable`, `frame`) with exact spill sizing, leaf elision, direct branches, and simple RHS fast paths |
| `main.asm` | CLI argument parsing and driver orchestration |
| `build.mk` | Make rules for `hydro`, `advise-hydro`, `test-hydro`, and `clean-hydro` |

## Implemented Today vs. Planned

- **Implemented & tested (`tests/hydro/run.sh`):**
  - Full 34-keyword lexer (`tests/hydro/fixtures/lex_all.hydro`) and negative diagnostic checks (`neg_*.hydro`).
  - Top-level `const`, `const assert(...)`, `struct` (`layout=c`), `function`, `export "c" function`, `extern "c"|"asm" function`, and raw `asm [=[ ... ]=]`.
  - Scalar primitives (`bool`, `u8..u64`, `i8..i64`, `usize`, `isize`, `f32`/`f64` storage), pointers (`*T`, `*const T`), fixed arrays (`[N]T`), `sizeof`/`alignof`/`offsetof`, `&x`, `p.*`, single-level `p.field` auto-deref, `p[i]`, explicit `as` casts, short-circuit `and`/`or`, signed/unsigned comparisons, compound assignments, `if`/`elseif`/`else`, `while`, `for i in lo ..< hi`, `break`/`continue`, `return` (0, 1, or 2 values).
  - Byte-identical `.asm` emission from both `hydro_a64` and `hydro_x64`, proven with `kyogre check --contracts` and executed on both `aapcs64` and `sysv_x64` (`e2e_suite.hydro`, `regressions.hydro`).
- **Specified for upcoming phases ([`docs/hydro-language.md`](../../docs/hydro-language.md), [`docs/hydro-shaders.md`](../../docs/hydro-shaders.md)):**
  - `enum`, `match`/`when`, context-inferred `.Variant`, `import ... as ...`, `pin`, `region`, `const if`/`const for`, method syntax (`T.method` / `x:method`), record literals (`{ ..., ..0 }`), call-site 2-value destructuring (`local a, b = f(...)`), typed inline `asm portable (...) [=[ ... ]=]`, fixed vectors/swizzles, GPU `shader`/`emit` lowering, and Tier-1 linear-scan register allocation.
