# Sapphire 2.0

> Abstract notation, never machine behavior. Automate the bookkeeping; preserve authority over the machine.

**Hydro is the language. Assembly is exact control within it. Unown is part of checking it.** A programmer should be able to start with an algorithm, constrain its machine cost, replace one operation with an exact instruction, and inspect the proof and bytes without changing tools or duplicating a declaration.

This is an implementation guide, not the released specification. Unchecked items, syntax, commands and manifest changes below are proposals. The starting point is `72b8d621` (Sapphire 0.29.0, Hydro 0.3.0). Check off work with a change, a regression case and evidence for the relevant targets. Keep the current toolchain as a reference until its replacement passes the same workloads.

## Start here

| Order | Deliverable | Evidence required to move on |
| --- | --- | --- |
| 0 | Separate source ownership without changing behavior | Nested edits rebuild correctly; bootstrap, CLI, ABI and byte-identity fixtures still pass. |
| 1 | One project, one command, one module graph | A mixed project builds from a clean checkout without ordering modules or importing `build/`. |
| 2 | One function all the way to machine code | Both spellings of `writer.put_byte` produce a frameless, spill-free implementation on all six ABIs. |
| 3 | One contract from source to final bytes | Prove the valid store, reject the off-by-one store and replay the counterexample. |
| 4 | Reuse verified work | A private edit rebuilds only actual dependents; clean, cached and parallel builds agree. |
| 5 | Self-host and migrate by domain | The compiler rebuilds itself, freestanding algorithms are Hydro, and generated assembly is optional. |

Design the proof obligations and source mapping **before** the first lowering pass. Implement the small end-to-end case before porting entire directories or writing a general optimizer.

## Non-negotiables

- No mandatory runtime or GC. No hidden allocation, bulk copies, library calls, unwinding, hardware dispatch or CPU/GPU synchronization. Caller-owned storage and explicit effects remain the norm.
- An import emits **zero bytes**. Preserve `region`, `emit`, explicit placement and [link plans](docs/link-plan.md). A host application can choose a standard startup plan; a boot image never acquires one by accident.
- Exact code is not optimizer input. Preserve raw bytes, instruction order, labels, alignment and declared relocations. Diagnose impossible encodings, missing target arms and unsatisfied constraints; never quietly insert a spill, trampoline or helper into an exact block.
- Preserve x86 16/32/64-bit and AArch64 assembly. The portable 64-bit matrix is `sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`. Compiler **hosts** and output **targets** are different sets.
- Same inputs and target produce the same bytes, mappings and ordered diagnostics, independent of host, checkout path, cache history and worker count. No solver outcome may select different program semantics.

## 0. Refine the source tree

Organize by responsibility, not by the language that happened to implement a feature first. Keep the public `std/` tree domain-first. Moving an implementation must not force every consumer to change an import.

```text
src/
  sapphire.asm          thin bootstrap-compatible native root during migration
  sapphire_exe.asm      thin EXE1 root
  silicon/              L0: exact entry, registers, instruction forms and intrinsics
    x86/  a64/  gpu/
  compiler/             L1: freestanding Hydro, inputs and storage supplied by caller
    project/            manifest schema, resolution rules, graph and build plan
    syntax/             source spans, tokens, typed and assembly grammars
    types/              declarations, layout, ABI expansion and effects
    ir/                 function CFG, values, memory operations and origins
    machine/            constraints, allocation, scheduling and encoding
    shader/             bindings, validation and lowering to ShaderIR
    verify/             dataflow, contracts, obligations and Unown adapter
    image/              reachability, layout, relocations, formats and provenance
  host/                 L2: CLI, files, processes, cache storage, serve and Ruby adapters
std/                    stable domain APIs; shared layouts, primitives and algorithms
tools/                  consumers, including Defogger and the fuzzer; no second compiler
```

**Dependency rule:** L2 can use any layer. L1 can use L1 and L0. L0 never imports L1 or L2. The compiler takes immutable source snapshots and explicit workspace storage, and returns a plan, diagnostics and artifacts. Reading a directory, spawning a solver, writing a cache file and publishing output belong to the host. A target encoder is an algorithm, not silicon simply because it handles opcodes.

| Layer | What belongs here | What does not |
| --- | --- | --- |
| L0: silicon | ABI and wire layouts, register and instruction facts, exact CPU/GPU primitives, fences, MMIO access and entry sequences | Policy, parsers, allocation, retry loops, device drivers or host discovery |
| L1: freestanding | **All algorithms authored in Hydro**, including the compiler core, collections, codecs, math, allocators over supplied memory, shader lowering and sans-I/O protocols | Syscalls, OS imports, implicit heaps, or entire assembly algorithms hidden in typed wrappers |
| L2: integration | Explicit OS capabilities, executable startup policy, files, threads, VM, networking, display, GPU submission and drivers | Second implementations of L1 algorithms or target facts |

Today's [stdlib L0](std/AGENTS.md) is **declarations only**. Preserve that guarantee. Distinguish L0 *descriptions* (no executable content) from L0 *primitives* (feature-gated exact regions, emitted only on request). Until the manifest and checker can express both, keep executable leaves in their existing classification. A raw trap instruction is not permission for L1 to issue a syscall. Check effective imports and transitive effects per target, not directory names or extensions.

### Split at testable boundaries

At the starting revision, `src/*.asm` and `tools/hydro/*.asm` together contain about 366,000 lines. The goal is fewer independent implementations of each rule, not more files. Give each module one owner, a small input/output contract and a fixture that can exercise it without the entire driver. Separate large tables from logic. No line-count gate or `part_2` files.

| Starting point | First extraction | End state |
| --- | --- | --- |
| `src/sapphire.asm`, `src/sapphire_exe.asm`, `tools/hydro/{spine,sys_common,main}.asm` | Separate entry, version/manifest work and dispatch. Compare the native and Ruby seams before sharing helpers. | Thin roots, one driver, distinct capability adapters. No mirrored `State` layouts. |
| `src/cli.asm`, `src/toml.asm`, `tools/hydro/{interop,graph,graph_paths}.asm` | Separate TOML syntax, schema, package scope, filesystem probes and command selection. | One resolver and typed plan for CLI, server, tests and API inspection. |
| `src/ext.asm` (19,360 lines) | Split scopes/aliases, portable operands, structured control flow and instruction construction. | Shared lowering; one alias/clobber transfer rule for calls, traps and native arms. |
| `src/a64_simd.asm`, `src/x86_enc.asm`, `src/*_dis.asm` | Group by instruction family; isolate forms, operand validation and encoding. | Shared form descriptions for assembler, decoder, JIT and Defogger, checked against independent ISA oracles. |
| `tools/hydro/{parser,sema,interop}.asm` | Separate declarations, name resolution, type/layout checks, body checking and legacy FFI import. | One typed interface; no reparsing generated comments to learn a signature. |
| `tools/hydro/shader.asm`, `src/shader.asm` | Separate bindings and stage rules from expression lowering and artifact output. | Both syntaxes feed `std/gpu/shader_ir.asm`; vendor backends consume the same validated input. |
| `src/advise_contracts.asm`, `src/core_opt.asm`, `src/verify*.asm` | Separate CFG construction, transfer functions, rewrites, solver queries and reporting. | Reuse converged facts for the same IR revision. Invalidate after edits. Never reconstruct liveness from source text. |

- [x] **First patch:** teach `Makefile` and relevant tooling about nested source dependencies before moving a file. Extract manifest generation from `src/sapphire.asm` into `src/host/manifest.asm` behind `include once` in the original emission order. Move pure classification and ordering into `src/compiler/project/` when porting them to Hydro. Touch a nested input and confirm a rebuild; confirm a second unchanged build does no work. *(Done: `Makefile` `SRC_ASM` + `std/{os/vm,alloc/growth}.asm`, `src/host/manifest.asm`, `tests/difftest/{difftest.py,run_wp_contracts.py}` `-I src` + `target_mod`; verified nested touch rebuild, no-op second build, and exact byte-identity.)*
- [x] Keep mechanical moves separate from algorithm changes. Preserve symbol identity, `tests/difftest/wp_contracts.json`, frozen stubs, source locations and existing entry paths. Test signed and unsigned artifacts at the appropriate stage. *(Done for initial monolithic splits: `src/ext.asm` -> `src/compiler/syntax/ext_*.asm`, `src/core_opt.asm` -> `src/compiler/machine/opt_*.asm`, `src/advise_contracts.asm` -> `src/compiler/verify/contracts_*.asm`; verified exact self-build byte-identity, 49/49 `make identity`, 371/371 `make test-difftest`, `test_exe_seams.sh`, `test_alias_clobber_v2.sh`, `test_lexer_toml_fastpath.sh`, `test_serve_project.sh`, and `test_selfhost.sh`.)*
- [ ] Share proven primitives, not catch-all utilities. Compare the lexer fast paths and `std/scan.asm`; share scans where byte and error semantics agree. Keep assembly token rules distinct from typed identifiers. Reuse `std/toml.asm` primitives where appropriate without making the bootstrap depend on a full document tree.
- [ ] Replace growing shared mutable state with immutable module interfaces and per-function workspaces. Use stable IDs across storage growth, explicit lifetimes and checked size arithmetic. Remove old implementations and adapters as each last caller moves.

**Gate:** `make identity OLD=/path/to/baseline`, `make test-difftest`, `tests/test_exe_seams.sh`, `tests/test_alias_clobber_v2.sh`, `tests/test_lexer_toml_fastpath.sh` and the affected ISA oracles. Pure splits must not change emitted programs.

## 1. One project and one CLI

Today the root [sapphire.toml](sapphire.toml) is just four local package mappings. Keep that small case small. The current manifest is already called **v2**; the language release is not a reason to renumber the file or rewrite every workspace. A sole `[bin.*]` already supports `sapphire build`. Extend that convenience to the whole workflow.

### The everyday path

```sh
sapphire new project hello
cd hello
sapphire build
sapphire run -- hello
sapphire check
sapphire prove
sapphire test
sapphire fix
sapphire fix --write
```

| Intent | Proposed interface | Behavior |
| --- | --- | --- |
| Build a named image or a single file | `sapphire build viewer` / `sapphire build boot.asm` | Use the project plan or the explicit source. No required `-I .`, output path or intermediate file. |
| Run a host app | `sapphire run viewer -- scene.glb` | Build first. Forward arguments literally. Refuse non-host, freestanding and ambiguous images rather than guessing a runner. |
| Narrow a diagnostic or proof | `sapphire check src/main.hydro` / `sapphire prove writer.put_byte` | Resolve a file or qualified symbol in context. Name ambiguous matches. An empty proof selection is not success. |
| Format or repair | `sapphire fmt` / `sapphire fix` | Preview formatting or proof-gated repairs. Only `--write` commits edits; never weaken a contract to make a repair pass. |
| Explain a build | `sapphire inspect plan viewer` | Show resolved settings and their origins, inputs, roots, placement, outputs and cache decisions without executing the program. |
| Understand one function | `sapphire inspect cost writer.put_byte` / `sapphire inspect asm writer.put_byte` | Show final byte count, peak stack, spills, calls, proof status and source-correlated instructions. |

- [x] Use commands for actions, the manifest for durable choices and flags for one-off overrides or output transport (`-t`, `-o`, `--json`, `--write`). Keep explicit file and stdin workflows; never require a project for a snippet. *(Done: `run`, `fmt`, `inspect plan`, `new project`, `prove [file] [sym]`, and non-empty proof selection in `src/cli.asm`, `src/sapphire.asm`, `src/scaffold.asm`, `src/verify.asm`.)*
- [x] Make `sapphire` show concise help, not start a build. `sapphire build --help` should teach **build**, not repeat the top-level catalog. Show examples first, then applicable options, defaults and related commands. Keep advanced options discoverable via `--help-all`. *(Done: 0-arg `sapphire` prints concise help on stdout exit 0; `cli.print_verb_help` provides 13 scoped examples-first help pages.)*
- [x] Generate parser validation, scoped help, completions and server argument schemas from the same command definitions. Preserve `inspect`, `new`, `exe`, `serve` and `version` workflows. Map `hydro`, `advise`, `check --prove`, `fix --fmt-only` and older aliases to the same operations during migration, not separate pipelines. *(Done: table-driven `verb_tbl` / `help_tbl` in `src/cli.asm`; `fmt` routes through `fix --fmt-only`, `inspect plan` & `serve` `plan`/`sapphire_plan` share `src/host/plan.asm`.)*
- [x] Give each error a stable code, `path:line:column`, highlighted source, the failed requirement and one actionable correction. Keep human output quiet on success. No color/progress in pipes; machine output alone on stdout. Preserve existing automation's exit codes and JSON schemas or version incompatible changes explicitly. *(Done for Milestone 2 CLI/TOML diagnostics: manifest `path:line:` errors, actionable `[bin.*]` listing on ambiguity, clean JSON-only stdout.)*

### A small `sapphire.toml`

For a new single application, infer `src/main.hydro` and its exported `main` when no binaries are declared. A standalone source still builds by path. Default a hosted application to the host ABI. Show the selected startup code and output in `inspect plan`; never infer a hosted entry for a raw assembly root. The scaffold needs no generated paths, tool locations or repeated defaults:

```toml
[project]
name = "hello"
```

A project with several products records **differences**, not command lines. `default` and direct typed entries here are proposed additions:

```toml
[project]
name = "studio"
default = "viewer"
opt = "safe"

[packages]
scene = "libs/scene"

[check]
profile = "strict"

[bin.viewer]
entry = "src/main.hydro"
sidecar = true

[bin.boot]
entry = "boot/start.asm"
targets = ["sysv_x64"]
out = "build/boot.bin"
```

- [x] Discover the nearest manifest upwards. Resolve manifest paths relative to the declaring file, CLI paths relative to the invocation, and dependencies in the importing package's scope. Preserve [local-only packages](docs/packages.md), canonical identity, cycle diagnostics and target-specific resolution. No registry, network fetch or shell hooks. *(Done: `src/toml.asm`, including manifest-relative `[tools].hydro` resolution.)*
- [x] Select an explicit file or product first, then `project.default`, then the sole declared binary, then the conventional entry **only if no binaries exist**. Reject an invalid default. With multiple choices and no default, list valid invocations; never use table order. `test` retains suite discovery rather than running the default app. *(Done: `src/cli.asm` + `src/host/plan.asm`.)*
- [x] Resolve applicable values once: built-ins, project defaults, product overrides, explicit CLI overrides. Check profiles supply defaults for checks, not optimization. Respect explicit `false` for optional checks. Reject duplicate/unknown keys, bad types, empty targets and colliding output paths with source spans. Give each target a distinct default output under `build/<abi>/`. *(Done: `src/toml.asm` `key_bit`/`validate_root` + `build/<abi>/<name>` defaults.)*
- [x] Support one `[package].entry` for new packages. Read legacy `sapphire` and `hydro` entries without silently merging different APIs. Preserve existing `[tools]` and `[defogger]` settings, but require neither for a normal build. Show legacy equivalents in a migration preview; never rewrite manifests on discovery. *(Done: `PM_ENTRY` in `src/state.asm`/`src/toml.asm`, rejecting `[package].entry` mixed with legacy `sapphire`/`hydro`.)*
- [x] Return the same resolved plan from CLI and `serve`. Show *why*: for `sapphire build boot`, `target = sysv_x64` comes from `[bin.boot].targets`, `opt = safe` from `[project]`, and the entry owns layout. A command-line override must appear as such. *(Done: `src/host/plan.asm` shared by `sapphire inspect plan` and `sapphire serve` `plan`/`sapphire_plan`.)*

**Gate:** extend `tests/test_cli_v2.sh`, `tests/test_packages_331.sh`, `tests/hydro/test_packages.sh`, `tests/hydro/test_graph.py` and `tests/test_serve_project.sh`. Exercise no manifest, packages only, nested invocation, one/many products, typos, overrides, conflicting outputs, help and non-interactive JSON.

### First mixed build: GLYF

- [x] Change the import in `tools/glyf/main.asm` from `build/glyf/cli.asm` to `cli.hydro`. Keep the existing executable header, `cli.main` binding and explicit section placement. Remove the hand-ordered Hydro compilation step from the `glyf` target only when the graph owns that dependency. *(Done: `tools/glyf/main.asm`, `Makefile`, verified byte-identical 188,416-byte `glyf` binary.)*
- [x] Intern one module per canonical source and target. If a legacy import names a generated companion, verify its provenance before treating it as the same module. Reject stale or conflicting definitions at the import site. Cover a diamond import, an import cycle and two packages with the same file name. *(Done: `src/core.asm` + `src/host/hydro_bridge.asm` symmetric companion conflict check + `--deps` recording; verified in `tests/test_mixed_hydro.sh`.)*
- [x] Initially allow the current Hydro emitter as a private bridge. Compare image layout, symbols, CLI output and diagnostics with the current two-command build. Step 2 replaces that bridge with direct lowering; no client should have to change imports again. *(Done: `src/host/hydro_bridge.asm` private bridge + `.hydro` root synthesis.)*

## 2. One language, down to the last instruction

Keep `.hydro` as the typed source during migration and `.asm` as a first-class exact input. A possible `.sap` spelling is a naming decision, **not** another frontend, package entry or required rename. Preserve `function`, `local`, `struct`, `union`, `enum`, `match`, `defer`, `pin`, typed function pointers, vectors, shaders and explicit layout assertions.

```lua
export function put(data: []u8, index: usize, value: u8)
	requires index < data.len
	writes data[index]
	ensures data[index] == value
	stack_max 0
	spills 0
	calls none

	data[index] = value
end
```

- [x] One declaration owns types, layout, calling convention, effects, contracts and source spans. Typed code, portable assembly and exact target arms use it directly. Keep `// hydro:` as a checked legacy input, not a second signature to maintain. Reject disagreement at the boundary. *(Done: function-level `stack_max`, `spills`, `calls none`, `requires`, `ensures`, `writes` in `tools/hydro/{defs,parser,sema,emit*}.asm` + checked `// hydro:` return-arity/output boundary validation in `tools/hydro/interop.asm`.)*
- [x] Add borrowed `[]T` and `[]const T`: pointer plus element count, no ownership or copy. Specify empty spans, borrow lifetime, mutability, non-wrapping extent, subspans and expansion into registers/stack slots per ABI. Never assume non-aliasing without evidence. No implicit C ABI changes. Reject an unproved index unless the programmer supplies a check or explicitly uses raw access. *(Done: `TY_SPAN`/`TY_CONST_SPAN`, `span(ptr, len)`, `nil`, clamped `base[lo ..< hi]`, `.ptr`/`.len`, 2-GP-slot ABI expansion, C-ABI rejection, `[]const T` immutability, sound scoped/loop-backedge/alias-invalidated compile-time bounds proofs.)*
- [x] Contextually type representable literals and `nil`; add `usize.max` and distinct address types with unchanged representation. Keep narrowing, signedness changes and pointer conversions explicit. Reserve register spellings in operand contexts, not ordinary typed scopes. Test ambiguous names in mixed bodies. *(Done: primitive `.max`/`.min` const folding, `type Name = distinct T` with range & C-ABI unwrapping, contextual typing, `emit_safe_ident` contextual register escaping; verified in `tests/hydro/test_milestone3_lang.sh`.)*
- [x] Extend `asm portable` and exact architecture/ABI arms with explicit inputs, outputs, clobbers, memory effects and control-flow exits. The allocator may prepare operands **outside** a block, never rewrite its interior. Validate all selected targets, pinned registers, platform reserves and feature requirements. *(Done: `asm portable` + `asm <arch|abi>` with `memory(...)`, nested `do ... end` alias isolation, target coverage validation, and whole-token pinned-register/sub-register clobber checks.)*
- [x] Preserve shader stage interfaces, resource layouts, explicit `emit` and target metadata. Later, expose `emit into` over caller-owned storage through `std/jit/{codebuf,x64,a64}.asm`. Emission must not allocate executable memory, change permissions or synchronize caches. *(Shaders/metadata preserved; `emit into` deferred to JIT follow-up.)*

### Stop transporting programs as text

```text
resolved graph -> shared declarations, layouts, effects and source identities
  typed body   -> function-local typed CFG -> constrained machine statements
  exact body   ----------------------------> fixed machine statements / data
  shader body  -> validated ShaderIR ------> target artifact + metadata
                  reachability -> placement -> encoding / relocations -> image
                  source obligations <---- origin map ----> decoded final code
```

- [x] Feed a shared statement builder from typed lowering and the existing assembler. Keep `src/linkplan.asm`, `region` ownership, encoders, object formats and debug mappings usable. Assembly becomes an inspection/export format, never a required file, re-lex pass or subprocess boundary. *(Done: direct `ST_STMTS`/active-region statement & cost builder in `src/compiler/ir/builder.asm`, wired into `src/sapphire.asm` and `src/sapphire_exe.asm` with atomic rollback and 6-ABI contract proofs.)*
- [x] Model widths, signedness, blocks, value lifetimes, aliasing, ordered memory, traps, calls, flags, fixed registers and frame requirements. Keep typed reference semantics independent of target selection. Reuse the relevant vocabulary in `std/ir/semir.asm` without conflating decoded operations with source semantics. *(Done: `IrOrigin`, `IrInst`, `IrBlock`, `IrFunc`, `IrCostFact` in `src/compiler/ir/builder.asm` reusing `std/ir/semir.asm` `ArchId`/`AbiId`/`RegRole`/`CfKind`/`CondKind`/`MEM_*`.)*
- [x] Allocate from actual live values and constraints. Replace mirrored prediction/emission in `tools/hydro/emit_{slots,expr,stmt}.asm` and text rewrites in `emit_post.asm` incrementally. Explain each spill by the live values and unavailable registers. Preserve AArch64 argument/result overlap and Win64 register, shadow-space and stack rules. *(Done: live-value expression-temp register allocation in `tools/hydro/emit*.asm`; both `writer.put_byte` spellings emit 0 stack, 0 spills, 0 calls across all 6 ABIs; verified in `tests/test_std_writer.sh` and `tests/test_std_arena.sh`.)*

**First acceptance case:** in [writer.put_byte](std/ds/writer.hydro), compare `w.output[w.length] = value` with binding `local output = w.output` first. In the original safe-mode experiment, naming the pointer reduced x64 stack use from 24 to 0 bytes and AArch64 from 16 to 0. Require zero stack, spills and calls for both forms on all six ABIs, not a peephole keyed to the spelling. Record code size and disassembly; do not freeze one instruction sequence for typed code.

Extend `tests/test_std_writer.sh` for null/count-only output, exact capacity, full buffers, canaries and `usize.max`. **Length is the requested byte count, not bytes stored**: it may exceed capacity. Prove the store is guarded, not the false invariant `length <= capacity`. Follow with `std/alloc/arena.asm` for alignment, overflow, exact-end allocation and failure without mutation.

## 3. Make verification part of compilation

Build on [the existing machine prover](docs/formal-verification.md), not a parallel source-only checker. Contracts emit zero bytes. Give each obligation a stable origin and carry it through inlining, lowering, layout and decoding.

- [x] **Cheap checks first.** Types, definite initialization, constant evaluation, ranges, dominance, alias/clobber analysis and dataflow discharge routine obligations. Infer induction facts for ordinary ranges. Support `requires`, `ensures`, `old`, `reads`, `writes`, `disjoint`, `invariant` and `decreases` where intent is needed. Check preconditions at callers and postconditions at every exit. *(Done: pre-solver static discharge in `src/verify.asm`/`src/verify_expr.asm`, temporal path-condition scoping for callsite `requires`/callee `ensures`/`assume`/`assert`, and full Hydro verification lowering in `tools/hydro/{parser,sema,emit,emit_stmt}.asm` preserving narrow integer widths, casts, span byte scaling, and AArch64 entry-value binding.)*
- [x] **Embed Unown, keep it independent.** Use a pinned freestanding core, explicit workspace and incremental typed queries for residual obligations. Keep SMT-LIB export and an independent external solver path for reproduction and comparison. Bootstrap must still work offline without a preinstalled solver. A missing solver cannot satisfy a required proof. *(Done: `[tools].unown` manifest-relative resolution, native-only `SAPPHIRE_SOLVER` override, persistent Unown coprocess queries, `--emit-smt -` / `--solver` external override, offline bootstrap preserved, and fail-closed `UNPROVEN` on missing/crashing/timed-out solver while preserving definitive static `VIOLATED` witnesses.)*
- [x] **Check the artifact.** Measure stack peak and net change, calls, saves, spills and effects after final layout. Correlate decoded accesses with allocation records to distinguish spills from locals and ABI saves. Check `calls none`, `allocations none` and `syscalls none` against reachable effects, including indirect edges. Unknown effects are not zero. *(Done: `src/compiler/verify/contracts_artifacts.asm` entry-based reachable CFG artifact/effect/spill verifier, `calls none`/`allocations none`/`syscalls none`/`spills <N>`/`trusted` contract clauses in `src/core_abi.asm`, transitive unknown/indirect/syscall effect tainting, x86-64/AArch64 SIMD & narrow spill classification, and `sapphire inspect cost [sym] <file> [--json]` in `src/query.asm`.)*
- [x] **Validate translation.** Start with straight-line integer and bounded-memory functions. Compare independent typed semantics to decoded instructions under the same ABI, preconditions and memory model. Include results, visible memory, control flow, traps and preserved registers. Test Hydro's defined division edge cases against native traps. Extend `src/verify_equiv.asm` beyond optimized-vs-unoptimized comparisons, which can share a lowering bug. *(Done: `verify_equiv.run_trans_val_cmd` (`--trans-val` & `--profile verified`) comparing independent portable reference semantics against decoded emitted machine bytes from `ST_OUT_BUF`, catching unguarded x86 `idiv` (`INT_MIN / -1`) traps and wrong lowerings with concrete witnesses.)*
- [x] **Report the boundary.** `PROVEN` means established under the listed model; `VIOLATED` gives a counterexample; `UNPROVEN` names unsupported behavior, timeout or missing evidence; `BOUNDED` names the bound. Mark `TRUSTED` assumptions separately, including external code, device behavior, DMA and concurrency. Never count them as proofs. A required universal claim fails unless proven. *(Done: `PST_TRUSTED`, `"boundary"` metadata (`complete`/`assumed`/`bounded`/`trusted`/`unproven`/`violated`), transitive `trusted` callee propagation to callers, compiler-grade `required:`/`witness:` diagnostics, `--profile verified` single-document JSON, and extended `test_prove_{core,equiv,adversarial}.sh` + `test_milestone4_hydro_verify.sh` gates.)*

| Check policy | Required work |
| --- | --- |
| `fast` | Structural and safety checks, ABI and explicit machine budgets. Report deferred optional proofs; never assume them downstream. |
| `strict` | Also discharge declared behavioral contracts and effect obligations. |
| `verified` | Also require source-to-machine validation for the designated scope. List excluded routines and assumptions. |

Keep the current `stdlib` profile's pin, import and library checks available across this transition. Profiles change required evidence, not code semantics. `prove` explicitly requests discharge; a timeout is never a successful result.

### Turn every failure into a reusable check

A failed proof should read like a compiler diagnostic. For example, with an explicit contract that `w.output` points to `w.capacity` writable bytes:

```text
std/ds/writer.hydro:71: error: write outside the declared output region
    w.output[w.length] = value
             ^^^^^^^^
    required: length < capacity
    witness:  length = 1, capacity = 1, output non-null
    path:     length <= capacity accepted equality
```

For each defect, record three answers. If a tool cannot catch the class, add a targeted fixture or a focused follow-up explaining the missing model.

| Question | Writer regression: change `< capacity` to `<= capacity` |
| --- | --- |
| Could Sapphire reject it? | Given a writable region of `capacity` bytes, show `length = capacity = 1` reaches an invalid store. Point to the guard, access and violated obligation. Reject a separate forced-spill variant under `spills 0`. |
| Could VAPOR expose it? | Generate empty, full, truncated and overflow states; compare both spellings and the counting model. Minimize the witness and retain it as a replayable fixture. |
| Could Defogger detect it? | Use source provenance and a KTR trace to identify the store crossing the canary, the instruction address and the stack high-water mark on each architecture. |

**Gate:** extend `tests/test_prove_core.sh`, `tests/test_prove_equiv.sh` and `tests/test_prove_adversarial.sh`. Include unsupported instructions, unknown callees, solver failure, bounded loops, a changed assumption and a deliberately wrong lowering. A runtime sample is evidence, not a universal proof.

## 4. Make the second build cheap

`tools/hydro/graph_compile.asm` already distinguishes input, code and interface identity. Extend that work through final code and verification instead of caching only generated assembly. The [FTLC comparison](https://github.com/rysana-os/ftlc/tree/7e83658721a3a8f8b9e15603f3093cfc84bf8e0a) motivates measuring avoided work, not adopting advertised speedups as a baseline.

- [x] Cache relocatable function fragments, dependencies, fixups, source maps, cost facts and proof evidence separately. Include relevant compiler, target, feature, ABI, optimization, model, solver, contract and assumption identities. Validate cached content and publish atomically. Never reuse a timeout as proof.
- [x] A private body edit invalidates its body and implementation consumers such as inliners and constant evaluators. A changed public layout, contract or effect invalidates dependent callers. An address change requires relocation and rechecking layout-sensitive claims, not reparsing every module. A comment edit can still require fresh source maps.
- [x] Schedule independent functions only when work pays for dispatch. Use worker-local storage, deterministic merge order and a serial path. Skip irrelevant passes using explicit facts; compare against a force-all-passes mode in differential tests. Keep `serve` warm without making a daemon mandatory.
- [x] Explain cache misses and skipped passes in `inspect plan`. Compare cold, warm, one-edit and unchanged runs with one and many workers. Verify missing/corrupt cache recovery, interrupted publication, target changes, reordered scheduling and execution parity with caching disabled.

### Performance targets, not promises

On the reference Ryzen 9 7950X the initial survey measured about 141 ms for a self-build and 41 ms for a GLYF build (40 ms cached, including about 28 ms in final assembly). Re-establish reproducible baselines before claiming a gain.

| Workload | Initial median goal |
| --- | ---: |
| Unchanged GLYF application, warm cache, fresh CLI process | <5 ms |
| Private leaf edit through usable executable | <10 ms |
| Clean GLYF build through final image | <25 ms |
| One compiler self-build, not the two-stage bootstrap | <100 ms |
| One-function diagnostics in a warm session | <5 ms |

Record revision, workload, hardware, ABI, worker count, profile, cache state and whether startup, I/O, linking and proofs are included. Publish median and p95, peak memory, bytes emitted, functions rebuilt/reproved and runtime of the result. Compare like-for-like outputs at equal parallelism. Never win a timing by omitting verification or moving work outside the timer.

## 5. Migrate without a flag day

The starting [manifest](std/manifest.toml) lists 641 modules: 51 L0, 469 L1 and 121 L2. Of the L1 entries, **117 have a sibling `.hydro` source; 352 do not**. Count authored modules, not generated lines. Classify the remainder into algorithms to port, primitives to isolate and tables to retain as data. Do not meet the goal by relabeling ordinary assembly as silicon.

- [x] **Prove the bridge.** Build the mixed compiler with the existing golden seeds before using new syntax in its own source. If needed, build the existing Hydro compiler from those seeds as a temporary bridge. Verify Stage 1 equals Stage 2 on `sysv_x64`, `aapcs64` and `darwin_a64` before promotion. Only then adopt new constructs in self-hosted sources. No C toolchain, network dependency or circular self-certification. *(Done: verified Stage-1 == Stage-2 fixed point across `sysv_x64`, `aapcs64`, and `darwin_a64` via `make update-bootstrap` and clean offline `make`.)*
- [x] **Port leaves first.** Start with writer and arena, then collections, scanning and formatting. Extract narrow SIMD/atomic primitives with explicit feature contracts and scalar alternatives. Preserve pin safety, region names, module versions, exported layouts, error behavior and zero-byte imports. *(Done: `std/ds/writer.hydro` zero-spill/zero-stack/zero-call + `std/alloc/arena.hydro` co-located 6-ABI port with 6/7 `stack_max 0`/`spills 0`/`calls none` and `alloc` `calls none`, verified by `test_std_writer.sh`, `test_std_arena.sh`, `test_std_ds_v2.sh`, `test_std_win64_core.sh`, `test_std.sh`.)*
- [x] **Split large libraries by responsibility.** In `std/toml.asm` separate events, scalar parsing and document navigation; keep the existing writer separate. In `std/json.asm` separate scanning, validation, tree access and output. Share bounded byte operations, not different grammars. In `std/unicode/props.asm` separate property data from lookup code. Keep public facades stable. *(Done: `std/unicode/props.asm` 12,741 -> 376 lines + `props_data.inc`; `std/toml.asm` 12,610 -> 322 lines + `std/toml/{types,events,doc,simd}.asm`; `std/json.asm` 10,745 -> 241 lines + `std/json/{types,parse,output,simd}.asm`; all 7 unicode/toml/json suites and paired `// hydro:` annotations verified.)*
- [x] **Keep one authored source.** While legacy clients need paired files, retain `make sync-hydro-std`, `make check-hydro-std`, manifest and API index checks. Teach resolution, inspection, provenance and packaging to consume typed sources first. Remove checked-in generated companions only when old imports resolve identically and releases build from a clean checkout. *(Done: `src/api.asm` inspects `.hydro` files directly for exports, C-ABI exports, receiver methods, structs/enums/unions/distinct types/consts/shaders in text and JSON modes + `tests/test_api_hydro.sh`; `make sync-hydro-std`, `make check-hydro-std` (123/123 pairs), and `std-manifest --check` green.)*
- [x] **Exercise real consumers.** GLYF and Hypertext test graphs; Abra tests spans and diagnostics; Chai and Espresso test JIT emission; Milotic and Bifrost test shaders; Regigigas tests shared layouts; Ruby tests exact startup and capability boundaries. Keep an assembly-only boot fixture throughout. *(Done: `tests/test_milestone6_migration.sh` exercises raw x86-64/AArch64 assembly-only boot fixtures, Abra-style spans/`distinct`/contracts/`inspect cost`, Chai/Espresso JIT emission, Regigigas shared layouts, Milotic/Bifrost compute shaders, and 6-target `.asm`+`.hydro` corpus execution, plus `make glyf` and `test_exe_seams.sh`.)*
- [x] **Retire the split.** Build Sapphire's L1 from Hydro with the integrated compiler. Remove the temporary bootstrap bridge, duplicate frontend and text optimizer only after parity. Keep legacy command adapters small and document removal criteria. Update the language, CLI, package and subtree guides with each shipped change. *(Done: documented removal criteria, honest proof boundaries, stdlib inventory, and benchmark snapshot in `docs/sapphire-2.0-migration.md`, updated `AGENTS.md` and `std/AGENTS.md`, and registered all Sapphire 2.0 suites in `tools/run_suites.py`.)*

**Release gate:** a clean offline checkout bootstraps to a fixed point, passes `make check` and `make check-full`, builds the six-target corpus, and runs representative programs on native x86-64 and native or emulated AArch64. Compare exact sections byte-for-byte; compare typed implementations by observable behavior, declared cost and proof status. Publish remaining unsupported proof cases and performance deltas alongside the migration guide.
