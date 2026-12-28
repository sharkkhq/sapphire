# Sapphire 2.0 Migration Guide

Sapphire 2.0 evolves Sapphire from a standalone bare-metal assembler with a separate Hydro frontend into a **unified verifiable machine programming toolchain** across all six ABI profiles (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`) while preserving handwritten assembly.

## 1. Everyday Workflow & CLI

- **New project:** `sapphire new project <name>` creates a minimal `sapphire.toml` and `src/main.hydro`.
- **Single-command build & run:** `sapphire build` resolves `[project].default`, a sole `[bin.*]`, or `src/main.hydro` automatically, creates output parent directories, and bridges direct `.hydro` roots and `.hydro` imports transparently (see `tools/glyf/main.asm` and `Makefile`'s `glyf` target). `sapphire run [bin|file] [-- args...]` builds and executes host binaries directly.
- **Formatting & planning:** `sapphire fmt` routes through `fix --fmt-only`; `sapphire inspect plan [bin|file] [--json]` (and `sapphire serve` `plan` / `sapphire_plan` RPC) reports resolved settings, origins, cache state, pass skips, and worker count.
- **Direct `.hydro` API inspection:** `sapphire inspect api <file.hydro> [--filter <q>] [--json]` inspects exported functions, C-ABI exports, receiver methods, structs, enums, unions, distinct types, constants, and shaders directly from `.hydro` source without requiring a generated `.asm` companion.
- **Machine-cost & verification profiles:**
  - `sapphire inspect cost [sym] <file> [--json]` reports exact post-layout code size, stack peak, spills, calls, allocations, syscalls, and proof boundary.
  - `--profile fast|strict|verified` selects static/contract/end-to-end verification strictness.
  - `--trans-val` runs source-to-machine translation validation against emitted bytes.
- **Incremental caching & parallelism:** `--no-cache`, `--cache-dir <dir>` / `SAPPHIRE_CACHE_DIR`, `-j`/`--jobs <N>`, and `--force-all-passes` control the content-addressed layered cache (`img/`, `frag/`, `dep/`, `fixup/`, `smap/`, `cost/`, `proof/`) and deterministic worker scheduler.

## 2. Unified Language Additions (`.hydro` & `.asm`)

- **Borrowed spans:** `[]T` and `[]const T` with `span(ptr, len)`, `nil`, `base[lo ..< hi]`, `.ptr`/`.len`, and compile-time bounds proof elimination.
- **Nominal machine types & integer bounds:** `type PhysAddr = distinct u64`, `usize.max`, `i64.min`, contextual typing, and contextual register names in ordinary typed code.
- **Function-level machine & behavioral contracts:** `stack_max <N>`, `spills <N>`, `calls none`, `allocations none`, `syscalls none`, `reads`, `writes`, `disjoint`, `trusted`, `requires`, `ensures`, `old(...)`, `result`, `invariant`, `decreases`, `assume`.
- **Mixed exact assembly:** `asm portable (...) [=[ ... ]=]` and target-specific `asm <arch|abi>` arms inside `.hydro` functions, with pinned-register protection (`r15`/`x28`) and target coverage checks.
- **Zero-spill expression allocation:** Live-value expression-temporary allocation eliminates unnecessary frame spills in leaf routines (`std/ds/writer.hydro` `put_byte`: 0 stack bytes, 0 spills, 0 calls across all 6 ABIs).

## 3. Standard Library Layering & Splits

Current `std/manifest.toml` snapshot (**649 modules**):

| Layer | Count | Notes |
|---|---:|---|
| **L0** (constants, structs, wire layouts) | 60 | Includes new `std/toml/types.asm` and `std/json/types.asm`. |
| **L1** (freestanding algorithms) | 448 | The manifest indexes canonical declarations directly. Across all layers, 461 modules are Hydro sources. |
| **L2** (OS / GPU / capability runtimes) | 141 | Unified cross-OS facades under `std/os/`, `std/gpu/`, `std/bifrost/`. |

Shipped Milestone 6 stdlib migrations and splits (public facades 100% stable):

- **Ported leaves:** `std/ds/writer.hydro` (0 stack / 0 spills / 0 calls on `put_byte`) and `std/alloc/arena.hydro` (all 7 routines ported, 6/7 `stack_max 0`/`spills 0`/`calls none`, `alloc` leaf `calls none`).
- **`std/unicode/props.hydro`** (`12,741 -> 376` lines): property tables split into `std/unicode/props_data.inc`.
- **`std/toml.hydro`** (`12,610 -> 322` lines): split into acyclic `std/toml/types.asm` and `std/toml/{events,doc,simd}.hydro` alongside `std/toml_writer.hydro`.
- **`std/json.hydro`** (`10,745 -> 241` lines): split into acyclic `std/json/types.asm` and `std/json/{parse,output,simd}.hydro`.

## 4. Honest Proof Boundaries & Remaining Unsupported Cases

Sapphire 2.0 reports five distinct outcomes (`PROVEN`, `VIOLATED`, `UNPROVEN`, `BOUNDED`, `TRUSTED`) and fails closed on missing/crashing/timed-out solvers (never caching `UNPROVEN` outcomes):

- **Supported today:** Register/stack/ABI contracts, post-layout `calls none` / `allocations none` / `syscalls none` / `spills <N>` reachability & fixed-point checks, pre-solver static discharge, symbolic VC checking via Unown (`requires`/`ensures`/`old`/`invariant`/`decreases`/`assume`), and portable-to-machine translation validation (`--trans-val`) for straight-line GP arithmetic/bitwise/branching/division routines.
- **Explicitly `UNPROVEN` / `TRUSTED` / `BOUNDED` today:**
  - Floating-point / SIMD lane-level translation validation (`--trans-val` fails closed as `UNPROVEN` on unsupported vector/FP instructions).
  - External FFI / OS syscalls / MMIO / DMA / concurrency semantics (must be explicitly marked `trusted` and propagate `boundary: "assumed"` to callers).
  - Multi-return Hydro tuple lowering in `std/alloc/arena.hydro:alloc` currently emits one temporary spill slot (`stack peak=24` on `sysv_x64`); single-return and void leaf functions achieve `stack_max 0` and `spills 0`.
  - Loops without inductive invariants or decreases measures remain `BOUNDED` or `UNPROVEN` depending on exploration depth.

## 5. Performance Snapshot (`rev=30048567`, AMD Ryzen 9 7950X, `sysv_x64`)

Historical three-run snapshot (`python3 tools/bench_milestone5.py --runs 3`), not a 2.0 qualification result:

| Workload | Cache State | Median (ms) | p95 (ms) | Target (ms) | Peak RSS (KB) | Output (B) |
|---|---|---:|---:|---:|---:|---:|
| `glyf_warm` | warm | 4.529 | 4.636 | < 5.0 | 18,376 | 188,416 |
| `private_leaf_edit` | warm + 1 edit | 1.087 | 1.154 | < 10.0 | 18,376 | 4,096 |
| `serve_warm_single_fn` | warm `serve` | 0.039 | 0.045 | < 5.0 | 18,376 | — |
| `glyf_clean` | cold / `--no-cache` | 40.494 | 42.505 | < 25.0* | 34,720 | 188,416 |
| `compiler_self_build` | cold / `--no-cache` | 143.576 | 144.004 | < 100.0* | 142,884 | 1,441,384 |

\* These historical measurements missed both cold targets. Removing the subprocess bridge does not establish new timings.

### Reproducing the six release workloads

Build `./sapphire` at each revision, then on the same native host run:

```sh
python3 tools/bench_milestone5.py --runs 30 --json > benchmark.json
```

Compare identical harness hashes and worker settings (`-j N`, default auto).
`--profile` labels the environment; it does not change compiler options.
`meta` records the checkout, tracked changes, compiler and harness hashes, CPU,
OS, ABI and run settings. Each workload reports the median, nearest-rank p95,
strict target outcome, peak RSS (KiB), image size and ordered `samples` with
raw milliseconds and observed `counters`. A target miss is reported, not a
validation failure. Failed validation aborts without publishing partial JSON.

Build timings include fresh CLI startup through exit, layout, image writing
and `--cache-report` I/O. Every image is newly materialized and executed
outside the clock. GLYF uses the pruned `tools/glyf/main.asm` root. The clean
compiler uses one `--no-cache --no-legacy-hydro-text` build of `src/sapphire.asm`,
not bootstrap. Clean means compiler caching disabled, not a flushed OS cache.
Warm builds prime a private cache once. Both edits change the expected exit
code each time. The new four-module Hydro baseline bypasses the image cache,
alternates a `noinline` leaf's size and checks fragment reuse. A separate untimed
clean image and symbol map verify byte identity and the changed leaf span.
Warm diagnostics time only a `serve` request/response after priming; RSS spans
the session. Each response must prove one function, then an untimed bad edit
must produce a contract violation. These changes preclude direct comparisons
with the historical table. Run `python3 tests/test_bench_milestone5.py` for a
short native smoke test.

## 6. Retired Adapters & Replacements

| Retired / Legacy Surface | Replacement in Sapphire 2.0 | Notes |
|---|---|---|
| Generated `std/**/*.asm` companion imports | Canonical `std/**/*.hydro` imports | Only generated companions (see `docs/milestone8-inventory.json`) move to `.hydro`; handwritten `.asm` modules (e.g. `std/host_exe.asm`, `std/os/fs.asm`, `std/os/vm.asm`) remain `.asm`. |
| `[tools].hydro` in `sapphire.toml` and external `hydro compile` build steps | Integrated in-process Hydro frontend (`[tools].hydro` accepted but ignored) | `sapphire build`, `sapphire check`, and `sapphire inspect api` lower `.hydro` roots and imports directly in-process with zero external `hydro` binary required. |
| External solver overrides (`SAPPHIRE_Z3` / ad-hoc solver env) | Embedded Unown verifier (default) | Use explicit `--solver <PATH>` (or `SAPPHIRE_SOLVER`), `--solver-budget <N>` (`SAPPHIRE_SOLVER_BUDGET`), or `--cross-check <PATH>` when invoking an external SMT solver; missing/crashing/timed-out solvers fail closed. |
| `make sync-hydro-std` / `make check-hydro-std` | `./sapphire std-manifest --write` / `--check` and `python3 tools/m8_inventory.py --check` | Manifest freshness and provenance inventory checks replace generated `.asm` companion syncing. |
| `--legacy-hydro-text`, `SAPPHIRE_LEGACY_HYDRO_TEXT` | Direct in-process Hydro lowering (sole path) | The legacy option is rejected and the environment variable has no effect. `--no-legacy-hydro-text` still selects strict diagnostics. For an explicit assembly export use `./hydro compile input.hydro -o output.asm`; builds no longer read or write `.scasm` cache entries. |

### Retained Public CLI Aliases (`--help-all`)

The following thin dispatch aliases in `src/cli.asm` remain supported for script compatibility until the major deprecation window closes:

- `advise` -> `sapphire check`
- `prove` -> `sapphire check --prove`
- `api` -> `sapphire inspect api`
- `scaffold` -> `sapphire new`
- `std-manifest` -> `sapphire std-manifest --write|--check`
