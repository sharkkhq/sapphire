# Sapphire 2.0: finish the compiler

> Abstract notation, never machine behavior. Automate the bookkeeping; preserve authority over the machine.

**One offline checkout, one compiler, no generated source required.** A developer should be able to change a typed function, build it, inspect its machine cost and verify its behavior without installing Hydro or Unown. The compiler must be able to do the same for its own source. Handwritten assembly remains a supported input, not a migration problem.

This roadmap starts at `b720c3fe`. The [migration guide](docs/sapphire-2.0-migration.md) records the first six milestones. The work below is open. Mark a task complete with a commit and reproducible evidence; close a milestone only when its exit test passes on the default path, not just an experimental path.

## Order of work

| Milestone | Depends on | What must change |
|---|---|---|
| [1. In-process Hydro](#1-in-process-hydro) | Existing mixed builds | Remove the child process from compilation. |
| [2. Direct lowering](#2-direct-lowering) | 1 | Remove the generated text round trip. |
| [3. Typed IR and allocation](#3-typed-ir-and-allocation) | First direct function in 2 | Make one function representation drive code generation and checking. |
| [4. Embedded Unown](#4-embedded-unown) | Can start now; integrate with 3 | Prove from typed obligations without an external solver. |
| [5. Incremental compilation](#5-incremental-compilation) | 2 and 3; proof reuse needs 4 | Reuse and relink unchanged functions within a target. |
| [6. Silicon L0 and typed L1](#6-silicon-l0-and-typed-l1) | Inventory now; ports use 2 and 3 | Separate exact primitives from freestanding algorithms. |
| [7. Typed self-hosting](#7-typed-self-hosting) | 1-3 and the required leaves of 6 | Build the compiler from its own typed source with an independent seed. |
| [8. Retire adapters](#8-retire-adapters) | 1-7 and consumer parity | Delete the obsolete implementation paths and generated companions. |

**First change:** extract the single-module compilation entry point from `tools/hydro/main.asm`. Call it from the existing Hydro CLI before wiring Sapphire to it. Keep the text emitter unchanged for this comparison. Changing process ownership, lowering and allocation at once would make a byte difference hard to explain.

## Invariants for every milestone

- **Exact means exact.** Preserve instruction order, bytes, alignment, relocations and region placement for exact inputs at the same layout. No inserted saves, spills or substitutions inside native blocks. For typed code, compare observable behavior, ABI, declared budgets and proof boundaries; justify code size and speed changes.
- **No implicit runtime.** No hidden allocator, runtime initialization, OS dependency, library call or CPU/GPU transfer. Reusable modules emit zero bytes on import. Preserve caller-owned storage and pinned `r15`/`x28`.
- **One target model.** Cover `sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64` and `darwin_a64`. Separate host capabilities from target ABI. Keep the Ruby EXE1 path free of ambient filesystem, process and cache assumptions.
- **One meaning.** Profiles change required evidence, not program semantics. Preserve `PROVEN`, `VIOLATED`, `UNPROVEN`, `BOUNDED` and `TRUSTED`, including assumptions propagated to callers. Never count a timeout, unsupported operation or bounded exploration as an unrestricted proof.
- **One reference per transition.** Keep the last working path as an explicit differential oracle until parity. Never retry a failed new path silently through the old one. Cache hits, worker order and warm sessions must not change bytes, diagnostics or proof meaning.

For every defect, record what Sapphire could reject statically, what VAPOR could expose by differential execution and what Defogger could observe in the binary. Add the smallest useful regression at the appropriate layer. Track any remaining general checker gap with a reproducer and an owner.

## 1. In-process Hydro

**Starting point:** `src/host/hydro_bridge.asm` hides a separate compiler invocation behind direct `.hydro` roots and imports. A warm cache can hide that boundary too.

- [x] Separate argument parsing, file access and process exit in `tools/hydro/main.asm` from parsing, semantic analysis and emission. Give the frontend immutable source snapshots, resolved options, target, module identities, diagnostics and caller-owned workspace. Return a result or a located error, never exit the host. (`5ad4ba57`)
- [x] Share module resolution across `tools/hydro/graph*.asm`, `src/host/plan.asm` and `src/core.asm`. Resolve package entries, relative paths, re-exports, target variants and mixed imports once. Detect cycles and duplicate source/companion identities independent of traversal order. (`29a96354`, `6e6da659`, `7e078344`)
- [x] Call the frontend from the native compiler and `serve`. Keep the standalone CLI as a thin client. Isolate per-request state, release failed workspaces and retain only immutable, dependency-validated session data. Keep host I/O outside the frontend. (`29a96354`, `6e6da659`)
- [x] Preserve `sapphire.toml`, depfiles, source locations and CLI/JSON diagnostics. Explain explicit legacy `[tools].hydro` use during migration; never require it for a normal build. Account for embedded frontend identity in cache keys. (`29a96354`, `6e6da659`)

**Exit test:** from an empty cache with no `hydro` executable available, build a typed root, a mixed package graph and `tools/glyf/main.asm` with `--no-cache`. Trace child execution to exclude a hidden compiler launch. Compare outputs with the old frontend on six ABIs. In one server session alternate targets, introduce an imported error, fix it and verify fresh results. Extend `tests/test_mixed_hydro.sh`, `tests/hydro/test_graph.py` and `tests/test_serve_project.sh`.

## 2. Direct lowering

**Starting point:** `src/compiler/ir/builder.hydro` can construct statements and cost facts. Its existence does not show that a Hydro function reaches the encoder without being printed and parsed again.

- [x] Define one module interface for types, layouts, constants, exports, calling conventions, clobbers, effects and contracts. Resolve names to stable identities; retain source spans through instantiation and emission. Derive interoperability metadata from declarations rather than scanning generated comments. (`feefa46f`, `7dc4ee48`)
- [x] Start with `std/ds/writer.hydro:put_byte`. Lower typed values, branches and stores into function-local blocks, then build machine statements directly in the correct active region. Roll back statements, labels, fixups and diagnostics consistently on failure. (`feefa46f`, `52559ce1`)
- [x] Extend to data, imported layouts, calls, multiple returns, loops, `defer`, spans, vectors, function pointers, `pin`, exact blocks and shaders. Parse programmer-written assembly once; preserve the existing shader lowering path. Do not route these cases through a hidden text fallback. (`52559ce1`, `7dc4ee48`, `d397eb8c`, `31958252`)
- [x] Carry `requires`, `ensures`, `old`, memory regions, loop obligations and machine budgets as structured data, not `// prove:` or `// hydro:` transport. Point errors in CLI, JSON and `serve` at the original source and related declarations. (`feefa46f`, `d397eb8c`)
- [x] Keep assembly rendering available on explicit request for inspection and differential testing. Instrument generated text bytes and parser entries by origin so an in-memory reparse is distinguishable from reading handwritten assembly. (`ed03b294`, `feefa46f`, `7dc4ee48`)

**Exit test:** disable the legacy renderer during a clean build. Compile the Hydro corpus, GLYF and `tests/test_milestone6_migration.sh` with zero generated assembly bytes consumed and zero generated-source parser entries. Compare public layouts, exports, relocations, behavior, contract outcomes and exact sections against the reference. A malformed typed import must name the `.hydro` file, not a synthetic buffer.

## 3. Typed IR and allocation

**Starting point:** live expression temporaries fixed the writer spill, but `tools/hydro/emit_slots.asm`, `emit_expr.asm`, `emit_stmt.asm` and `emit_post.asm` still divide responsibility for predicting, emitting and rewriting code.

- [x] Finish the function IR around `IrFunc`, `IrBlock`, `IrInst`, `IrOrigin` and `std/ir/semir.asm`. Represent typed values, block arguments, explicit control-flow edges, widths, signedness, traps, memory ordering, alias information, call effects and ABI constraints. Keep scratch storage proportional to actual work. (`fbb13d87`, `8a7ad3ce`)
- [x] Verify block edges, definitions and uses, type agreement, memory widths, reachable exits and source provenance before allocation. Reject malformed IR with the responsible stage and source location. (`2fce0f28`, `2ed4ce03`)
- [x] Compute liveness across joins, backedges and calls. Allocate GP, FP and vector values deterministically; handle overlapping argument/return registers, fixed operands, parallel copies, pinned registers, clobbers, callee saves and exact-block barriers. Make frame layout and spill decisions once. (`2fce0f28`, `8a7ad3ce`, `2ed4ce03`)
- [x] Move useful text rewrites onto typed or machine statements with explicit preconditions. Remove duplicate spill prediction as each path switches. Preserve pass-skip versus `--force-all-passes` differential coverage. (`72e05e49`, `2ed4ce03`)
- [x] Reconcile planned costs with decoded final code in `src/compiler/verify/contracts_artifacts.asm` and `sapphire inspect cost`. Explain a missed budget with live values, spill reason, source operation and final instruction. Do not weaken a contract to clear a gate. (`72e05e49`, `2ed4ce03`)

**Exit test:** extend `tests/test_std_writer.sh` and `tests/test_std_arena.sh`. Both writer spellings and the two-result `arena.alloc` must use **zero stack bytes, spills and calls** on all six ABIs. The latter currently peaks at 24 stack bytes on `sysv_x64`. Exercise forced pressure, cyclic copies, Win64 stack arguments, AArch64 return overlap and live values across exact blocks. Check runtime results and disassembly; a deliberately impossible budget must fail.

## 4. Embedded Unown

**Starting point:** Sapphire constructs verification conditions and can discharge simple facts, but `src/sys.asm` still mediates external solver execution. Current translation validation starts from portable operations, not the original typed function.

- [x] Pin a reproducible, license-compatible snapshot of Unown's freestanding core and document its update procedure. Keep upstream independently buildable. Supply an offline bootstrap path that can build the checker without first trusting that checker to certify itself. (`5fcc65ed`, `70018357`)
- [x] Introduce a small solver interface for typed terms, assertions, scoped queries, resource limits, outcomes and model extraction. Use caller-owned arenas and isolated per-worker sessions. Keep SMT-LIB export and explicitly selected external solvers for independent comparison. (`5fcc65ed`, `70018357`)
- [x] In `src/verify.asm` and `src/verify_expr.asm`, discharge structural, constant, range and dataflow facts first. Lower remaining obligations directly to Unown terms. Preserve width, signedness, entry state, path order, aliasing and memory effects. Never let later assumptions prove earlier obligations. (`378f9a6d`)
- [x] Extend `src/verify_equiv.asm` and `src/verify_isa.asm` to compare independent pre-optimization typed semantics with decoded final bytes. Compare returns, visible memory, control effects and traps. Publish supported operations and reject unsupported required proofs explicitly. (`378f9a6d`, `cf686820`)
- [x] Report source-level witnesses, assumptions, bounds and solver identity. Turn a concrete failing model into a replayable VAPOR case and correlate it with Defogger instruction provenance. Keep profile behavior and proof status identical across CLI and server. (`378f9a6d`, `cf686820`)

**Exit test:** with external solvers absent and proof cache disabled, prove a nontrivial symbolic case and obtain a replayable counterexample for the writer `<` to `<=` mutation. Cross-check supported queries with an independent backend. Inject incorrect lowering, stale assumptions, resource exhaustion and unsupported instructions. Extend `tests/test_milestone4_hydro_verify.sh` and `tests/test_prove_{core,equiv,adversarial,loops_calls}.sh`. Report disagreements; never choose whichever answer passes.

## 5. Incremental compilation

**Starting point:** `src/host/cache.asm` stores images and function artifacts. `src/compiler/machine/parallel.asm` schedules target checks. Neither demonstrates reuse of compiled functions after an edit within one target.

- [x] Separate public interface, implementation and proof identities. Record actual dependencies on layouts, constants, inline bodies, target features, compiler and solver versions, optimization settings, contracts, assumptions and resolved imports. Track newly appearing target overrides as well as changed files.
- [x] Store relocatable code and data, symbolic fixups, alignment, source maps, cost facts and proof evidence. Validate schema, lengths, dependencies and digests before reuse. Publish atomically; handle interrupted writes, concurrent readers and corrupt entries by rebuilding affected work.
- [x] Load clean fragments **before** lowering or encoding. Recompute layout, branch ranges, relocation values and final-code checks after edits. Revalidate any evidence that depends on changed addresses or bytes. Never reuse `UNPROVEN` as proof.
- [x] Schedule independent functions within a single target using worker-local storage and measured work estimates. Keep a serial path for small jobs. Commit symbols, diagnostics, fragments and layout in stable source order regardless of completion order.
- [x] Share invalidation between fresh builds and `serve`. Report actual lowered, encoded, reused, relinked and reproved functions with reasons. Distinguish planned work from observed work and image hits from fragment hits.

**Exit test:** extend `tests/test_milestone5_cache.sh` and `tools/bench_milestone5.py` with a real multi-module edit. Exclude whole-image hits. Change one non-inlined private leaf so its size changes: only that body should recompile, unchanged callers must be reused and relocated, and execution must show the new result. Then change an inline body, exported layout, assumption and target override separately and assert the affected sets. Compare bytes, diagnostics and evidence with clean `--no-cache` builds under `-j 1`, multiple workers and reversed scheduling.

## 6. Silicon L0 and typed L1

**Starting point:** `std/manifest.toml` records 53 data/layout L0 modules, 475 L1 modules and 121 L2 modules. Of L1, 118 have Hydro sources and **357 are assembly-only**. Counts will change as modules split; classify by responsibility, not extension.

- [x] Generate a migration inventory from the manifest and resolved import graph: canonical source, public facade, dependencies, target coverage, consumers, tests and remaining exact operations. Account for every original L1 module through ports, splits, merges or justified reclassification. (`tools/std_l1_inventory.py`, `docs/milestone6-inventory.{json,md}`; 475/475 baseline L1 modules accounted for)
- [x] Define L0 as layouts, constants and irreducible silicon primitives. Distinguish data-only declarations from explicitly emitted instructions in manifest tooling. L0 depends only on L0; L1 uses L0/L1; L2 owns OS, device and capability integration. Enforce edges and cycles mechanically. (`src/host/manifest.asm`, `tools/std_l1_inventory.py --check`: `L0:data=57`, `L0:silicon=3`, `L1:code=448`, `L2:code=141`, 0 forbidden edges, 0 cycles, silicon-op guard active)
- [x] Extract exact primitives behind typed contracts. Keep boot code, traps, register access, fences and ISA-specific operations exact. Encoding an instruction, parsing a format and choosing an algorithm are not themselves silicon operations. Do not hide unported algorithms in L0 or opaque assembly blocks. (`std/atomic.asm`, `std/arch/cpu.asm`, `std/ffi.asm` in `L0:silicon`; `std/i386/heap.asm` explicitly retained in `L1` as the sole 32-bit `bits 32` cdecl scope exception)
- [x] Port in dependency order: allocation and byte utilities, shared scanning and data structures, parsers and encoders, then larger math, media and other freestanding algorithms. Deduplicate common operations only after comparing error, overlap, alignment and ownership semantics. Use `std/json/` and `std/toml/` as facade tests. (Waves 1–6 complete: 447/447 64-bit L1 modules canonical Hydro across `c410de47`, `82557124`, `79f5ee1b`, `4fd002e8`, `c8a8da47`, `be7eb503`, `d73bfbbf`)
- [x] Preserve module names, versions, imports, layouts, calling conventions, region emission and pin safety. Refresh the manifest and API indexes from canonical sources. Keep `make check-hydro-std` green while generated companions still serve consumers. (`make check-hydro-std`: 461/461 fresh; `./sapphire std-manifest --check` green)

**Exit test:** every L1 algorithm has canonical Hydro source; no unexplained assembly-only entries or forbidden edges remain. For each batch verify zero-byte imports, ABI/layout parity, boundary inputs, differential runtime results, installed package resolution and machine budgets. Run `make test-std` and the affected platform suites. Publish the inventory delta, including where every moved primitive went.

## 7. Typed self-hosting

**Starting point:** the compiler is self-hosted in assembly. Compiling user Hydro programs is not the same as bootstrapping a compiler whose own sources import Hydro.

- [x] Establish a transition seed **before** introducing typed compiler dependencies. Build the assembly revision containing the integrated frontend with the current golden seeds. Prove the fixed point and verify that the candidate can compile a mixed compiler root offline. Retain a reproducible rollback revision. (`dd0128a6`, `023709ed`, rollback `fdd335cd` recorded in `docs/milestone7-seed-provenance.md`)
- [x] Separate immutable module inputs, function workspaces and host services from the shared state in `src/state.asm`. Keep `src/sapphire.asm` and `src/sapphire_exe.asm` as small platform composition roots sharing the same freestanding compiler core. (`02e87c43`, `158fe58a`: `src/sapphire.asm` 2,566→26L, `src/sapphire_exe.asm` 247→90L sharing `src/compiler_core.asm`, `src/driver.asm`, `src/state_aliases.asm`; `ModuleInputView`, `FnWorkspaceView`, `HostServiceView` in `src/state.asm`)
- [x] Port one deterministic leaf first, then shared scanning and diagnostics, module interfaces, frontend, IR, allocation, encoders and verification. Port host planning and cache policy separately from process and filesystem primitives. Use stable typed boundaries; delete duplicate implementations after differential parity. (13 canonical `.hydro` compiler modules wired directly with zero generated `.asm` companions: `src/ieee.hydro`, `src/abi_profiles.hydro`, `src/scan_common.hydro`, `src/macho_sign_core.hydro`, `src/host/{cache,plan}_policy.hydro`, `src/compiler/ir/{builder,mod_iface_core,verify_core,regalloc_policy}.hydro`, `src/compiler/machine/opt_facts_core.hydro`, `src/compiler/syntax/ext_policy.hydro`, `src/compiler/verify/alias_policy.hydro`; deleted `src/ieee.asm`, `src/abi_profiles.asm`, `src/compiler/ir/builder.asm` and duplicate `.asm` bodies across `94d05ca9..b21b45c7`)
- [x] Keep an explicit inventory of remaining handwritten assembly with a machine-level justification. Avoid circular imports between the compiler, its standard library and Unown. Test the minimum seed path without an installed toolchain, solver or network. (`tools/src_m7_inventory.py --check`, `docs/milestone7-inventory.{json,md}`, `tests/test_milestone7_selfhost.sh`; `106` `src/` files accounted for, `0` companions, `0` cycles, `0` forbidden cross-domain edges across `src/`/`std/`/`tools/hydro/`/`third_party/unown/`; offline `PATH=""` `sapphire-noverify` full rebuild verified)
- [x] For each bootstrap promotion compare Stage 1 and Stage 2 from the same sources and options with caches disabled, then repeat with Stage 3. Check cross-host output, EXE1 seams and seed checksums. Use `make update-bootstrap` only after independent reproduction and review. (`tools/update_bootstrap.sh` hardened with `--no-cache --no-legacy-hydro-text` Stage-1==2==3, `qemu-aarch64` Stage-3 + `sysv_x64`/`darwin_a64` cross-host identity, Mach-O SuperBlob/CodeDirectory + `LC_DYLD_INFO_ONLY` validation, and `tests/test_exe_seams.sh`; final goldens promoted after dual adversarial review)

**Exit test:** a clean checkout builds the typed compiler and embedded verifier from each supported golden host seed (`sysv_x64`, `aapcs64`, `darwin_a64`) without a prebuilt Hydro executable or generated compiler sources. Require byte-identical successive stages per target and matching cross-host target outputs. Record native, emulated and cross-built evidence separately. Run `tests/test_selfhost.sh`, `tests/test_exe_seams.sh`, `make test-difftest` and compiler self-contracts.

## 8. Retire adapters

**Starting point:** deleting generated files before migrating their readers breaks clean builds. Removing exact assembly support is not a goal.

- [x] Inventory generated companions and consumers by provenance, not filename. Include `std/`, tools, tests, examples, build scripts, public packages and downstream projects. Distinguish generated source from handwritten siblings, data tables and bootstrap binaries.
- [x] Migrate real consumers in waves: GLYF and Abra, Chai and Espresso, Milotic and Regigigas, then Ruby, Bifrost and the compiler. Record repository revision, command, target and outcome. Exercise JITs, shader output, shared layouts and raw boot bytes. Synthetic fixtures do not replace downstream builds.
- [x] Switch API discovery, package resolution, depfiles, manifests, editor tooling and CI to canonical declarations. Diagnose ambiguous old/new imports. Document replacements for generated paths, `[tools].hydro`, solver overrides and retired commands before removing compatibility behavior.
- [x] Prove a clean build with generated companions absent, then delete those files and obsolete sync/freshness rules. Replace them with a gate rejecting regenerated tracked companions and dependencies on build-directory assembly. Keep explicit assembly export and handwritten `.asm` roots/imports.
- [x] Remove `src/host/hydro_bridge.asm` subprocess plumbing, duplicate frontend drivers, text-only optimization paths and obsolete cache formats after their last callers migrate. Retain public CLI aliases until the documented deprecation window closes. Update `README.md`, `AGENTS.md`, subtree guides, `sapphire.toml` examples and the migration guide together.

**Exit test:** unpack a clean source distribution with empty caches, no generated companions and no external Hydro or solver on `PATH`. Bootstrap, build, run, check, test, inspect and serve mixed programs. Verify dependency traces and tracked files after a second build. Removing one canonical source must cause a located error, not recovery from stale generated text.

**Evidence:** [downstream revisions and commands](docs/milestone8-downstream.md), [migration notes](docs/sapphire-2.0-migration.md), `make check-hydro-sources` and `bash tests/test_milestone8_offline.sh`. The standalone Hydro exporter remains available; Sapphire builds do not use it.

## Performance and release evidence

Use `python3 tools/bench_milestone5.py --runs 30` as the starting harness. These are historical medians from `30048567` on a Ryzen 9 7950X, Linux `sysv_x64`, not fresh measurements or guarantees.

| Workload | Baseline | Target median |
|---|---:|---:|
| Unchanged GLYF, fresh CLI, warm cache | 4.529 ms | <5 ms |
| Private leaf edit through executable, existing fixture | 1.087 ms | <10 ms |
| Warm single-function diagnostics | 0.039 ms | <5 ms |
| GLYF, clean `--no-cache` | 40.494 ms | <25 ms |
| Compiler self-build, clean `--no-cache` | 143.576 ms | <100 ms |

Measure the real edit from milestone 5 separately from the small fixture. Record revision, hardware, ABI, workers, profile, cache state, sample count, median, p95, peak RSS, output size and work counters. Include startup, I/O and final layout. Validate the result before timing it. Profile cold stages independently; removing a Hydro subprocess cannot by itself speed up an assembly-only self-build. Report misses rather than changing workloads or skipping checks.

### Release checklist

- [ ] All eight exit tests are reproducible from pinned sources. Register durable regressions in `tools/run_suites.py`. Publish outstanding unsupported proof cases, trust boundaries and performance deltas.
- [ ] Clean offline bootstrap reaches a fixed point on all golden hosts. `make check` and `make check-full` pass; record hardware-dependent runs and any unavailable coverage explicitly.
- [ ] Build the six-ABI corpus and execute representative programs on native x86-64 and native or emulated AArch64. Compare exact regions byte-for-byte and typed code by behavior, machine budgets and proof status.
- [ ] Publish the downstream migration matrix, remaining exact-assembly inventory, seed provenance, benchmark results and removal notes. No release claim depends on an unrun consumer, a warm cache or a legacy fallback.
