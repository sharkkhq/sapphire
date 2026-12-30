# Sapphire after 2.0

**Fix downstream blockers, give graphics one home in Bifrost, and make the first successful build easy to reach.** Keep 2.0 usable while the next release takes shape. Ship compatible fixes independently; do not slip an import break into a patch release.

Start the correctness work, graphics baseline and documentation inventory in parallel. Migrate consumers before deleting `std/draw2d/`. Publish the new paths and examples with the cutover, not before.

## 1. Work the open issues from evidence

This is a priority order for the [64 open issues](https://github.com/sharkkhq/sapphire/issues?q=is%3Aissue+is%3Aopen) on 2026-12-29, not a promise to ship every request together. GitHub owns live status. Reproduce against the current tree first. If a feature already works, contribute the missing regression or example rather than another API.

- [x] **Correctness first.** Isolate undefined return-register reads (#364) and ELF text relocations (#365). Check AMD `cmd_begin` (#366) and ARM64 atomic helper clobbers (#367) against emitted instructions. Make the IR3 verifier budget reproducible (#368) without weakening checks. Attach a minimal failing case and passing evidence to each issue.
- [x] **Qualify downstream early.** Run the Milotic and Defogger Studio pin checks (#382) independently of new features. Use [#383](https://github.com/sharkkhq/sapphire/issues/383) to track the full Hydro-only application, not to move downstream source changes into Sapphire.
- [x] **Build and link real libraries.** Verify include order (#346), host and asset linking (#347, #349), optimization and symbols (#348). Then qualify seven-argument callbacks (#369), direct external calls (#370), interface-only imports (#371), exported object roots (#372) and reachable regions (#373). Inspect layouts, symbols and relocations, then link and call from an independent consumer.
- [x] **Finish the desktop path.** Pair immutable assets (#374), CPU dispatch (#375), shader bundles (#376) and measured UI leaf contracts (#381) with the Bifrost work below. Exercise GUI startup (#377), image placement (#378), window deadlines (#379) and JIT slab lifetimes (#380) from ordinary Hydro roots.

**Exit for #383:** independently linked libraries and a desktop reference build need no application assembly or generated companions. Preserve mixed-language use, C layouts, strict ELF shared links and explicit storage. Report build, object inspection and execution separately for all six 64-bit profiles, with size and timing deltas against 2.0.

## 2. Make Bifrost the only rendering API

Bifrost already has a full CPU driver (`std/bifrost/drivers/cpu.asm`). Use one drawing API and the same `std/bifrost/ui2d.hydro` batches for CPU and GPU drivers, including headless CPU rendering. Do not recreate `draw2d` as a parallel software renderer. Keep format decoding, font shaping and math independently usable.

- [x] **Freeze behavior.** Inventory exports, layouts and call sites for all twelve modules. Record exact CPU outputs and representative timings for scalar and accelerated paths. Include empty and clipped rectangles, odd strides, alpha boundaries, overlapping blits where supported, glyphs, icons and VEX rasterization. Capture GPU reference frames and batch counts separately.
- [x] **Map operations, not files.** Match `blit`, `surface`, `atlas`, `icon`, `sdf`, `blur` and `tonemap` to existing Bifrost draws, resources and passes. Fill gaps in the shared API and drivers. Retain only needed `color`, `geom` and `motion` helpers; integrate useful `pixel` and `pixel_dispatch` kernels into the CPU driver. Publish a migration table covering replacements and any layout, ordering, rounding or error differences. Keep scalar fallback and feature checks ahead of specialized instructions (#375).
- [x] **Move drawing out of consumers.** Separate GLYF and VEX data handling from rendering. Put drawing adapters in Bifrost; avoid a dependency cycle back through font or vector parsers. Migrate `tools/defogger/ui/`, `tools/glyf/main.asm`, `tools/svg2sapphire.py`, examples, fixtures and downstream reference builds. Verify headless rendering with no GPU initialization and zero bytes on unused imports.
- [x] **Cut over once.** Land the import migration and deletion together in a breaking release. Remove `std/draw2d/` rather than shipping a permanent forwarding layer. Update `tools/std_l1_inventory.py`, `tools/run_suites.py`, test names and package contents. Regenerate the manifest and indexes with `./sapphire std-manifest --write`. Reject old imports in active sources and generated examples; retain historical evidence and migration notes.
- [x] **Prove parity before optimizing.** Run `make test-std test-gfx test-gpu` and the Defogger UI suites in `tools/run_suites.py`. Run the same scenes through the CPU driver (AOT and IR) and available GPU drivers. Check exact pixel operations byte for byte against the old outputs and compare rendered frames within documented tolerances. Measure memory, frame time, draw calls and upload bytes on the same workloads. Investigate regressions before accepting the cutover.

### Graphics follow-through

- [x] Resolve upload scratch sizing (#352) and independent U/V wrap (#353). Measure actual device and shader limits before changing texture binding (#351). Test boundary counts, unsupported configurations and layered materials.
- [x] Connect shaped runs and optional MTSDF assets (#327) to batched glyphs and incremental atlas uploads (#328). Compare text placement, clipping and upload work on cold and warm frames.
- [x] Qualify VEXTRA UVs (#354), checked scene snapshots (#355) and indexed shader fetches (#356) in a rendered example. Decide asset naming and compatibility (#357) before publishing new examples; distinguish file extensions from on-disk format changes.

## 3. Rewrite the front door and refresh every guide

- [x] **Inventory every tracked documentation file.** Cover `docs/`, all READMEs, release and bootstrap guidance, specifications, examples, all `AGENTS.md` and `SKILL.md` files and linked references. Assign each a disposition: verify, rewrite, merge, regenerate or archive. Preserve dated benchmark, inventory and provenance data; label historical material instead of rewriting results. Resolve every entry before sign-off.
- [x] **Reserve marketing copy for READMEs.** Make the root `README.md` the product landing page. Give each project-owned subdirectory README a concise pitch for its own audience and a clear next step, not a repeat of the root pitch. Keep specifications, guides, release notes and agent instructions factual and task-focused.
- [x] **Show Sapphire in action.** Lead with who Sapphire is for and why explicit machine behavior matters. Show one runnable example, the shortest clean-checkout build/run path and the expected result. Back the pitch with verifiable claims about self-hosting, portability and contracts. Link to Hydro, Bifrost, Defogger, installation and the reference. Move long examples, flag lists and the repository tour out of the first read.
- [x] **Rebuild `docs/README.md` around tasks.** Give newcomers paths to build, check, render and debug. Give maintainers one canonical reference per topic. Reconcile CLI examples with current help, library names with `sapphire api`, and target claims with qualification evidence. Remove obsolete implementation banners and generated-companion instructions. Add a tested graphics migration guide and link it from `std/README.md`, `docs/bifrost.md` and release notes.
- [x] **Minimize agent context across the toolchain.** Put universal constraints and routing in root `AGENTS.md` only. Keep subtree guides to local invariants, pitfalls and focused checks. Give every `SKILL.md` a precise trigger, shortest working commands and success criteria. Prefer targeted API queries and on-demand references to embedded catalogs. Remove repetition, not safety rules or standalone usability.
- [x] **Measure tokens per task.** Compare before/after input tokens for representative build, check, debug, shader, rendering and release tasks across Sapphire, Hydro, std, Bifrost, VAPOR and Defogger. Count inherited guides, activated skills and required lookups together. Keep the shortest version that completes each task correctly without extra retries. Test skills outside the checkout and verify the published `sharkkhq/sapphire-skills` copies.
- [x] **Test the reader journey.** From a clean checkout, follow the README verbatim, run the skill recipes and compile runnable snippets. Check links, anchors, import paths and packaged docs. Mark platform prerequisites and distinguish illustrative fragments from runnable programs. Keep these checks with the existing suites so future changes cannot silently stale the guides.

## 4. Queue the remaining requests by dependency

| Queue | Next deliverable | Acceptance evidence |
|---|---|---|
| Storage and decoding | Done: positional I/O (#335), checked byte cursor (#338), open/create, identity and directory sync (#339), Hydro directory and descriptor access (#359) | Short transfers, partial progress, truncation, overflow, shared-fd concurrency and exclusive creation verified across supported hosts. |
| Hydro system APIs | Done: polling (#358), local IPC (#336), sockets (#360), threads and waits (#361), terminal lifecycle (#362), subprocesses (#363) | Caller-owned event loops, local IPC with OS peer credentials, timeouts, errors and cleanup verified without parsing native records. |
| Resource reporting | Done: memory headroom (#337) and Windows allocation attribution (#326) | Constrained/unconstrained hosts, nested cgroup ancestor ceilings, Windows system-frame skipping, descending byte sort, coverage note and CLI help verified. |
| Graphs | Done: weighted search (#340), grid distances (#341) and optional SIMD evaluation (#342) | Paths and costs matched against scalar Python oracle across x64/AArch64/i386; SIMD kept strictly opt-in after contiguous and full-search benchmarks. |
| Platform qualification | i386 C interoperability (#286). Done: Snapdragon X Elite readback (#285) | Separate ABI inspection from execution; [live X1-85 readback measurements](docs/bifrost.md#adreno-dxg-readback) cover driver 31.0.148.0. |
| Architecture proposals | Mainframe (#178), CISC (#179), micro (#180), RISC (#181), embedded (#182), VLIW (#183), DSP (#184), modern open (#185), bytecode (#186) and GPU (#187) | Scope each independently. Require a real consumer, reference fixtures and a testable first target before scheduling implementation. |
| Upstream kernel reports | Track #1, #2, #3 and #4 separately from Sapphire fixes | Record upstream status, affected versions and safe operating guidance. Do not run system-destabilizing reproducers in routine qualification. |

## 5. Release gates

- [x] For each defect, record what Sapphire could reject statically, what VAPOR could expose by differential testing and what Defogger could observe in emitted code. Add a durable regression or link a focused tooling follow-up. Close issues with the tested revision, commands, targets and remaining limitations.
- [x] Keep compatible fixes releasable from the stable line. For the graphics break, require the migration table, updated downstream pins, a working headless path and a clean search for retired imports. Publish upgrade instructions before asking users to switch.

<a id="91-reproduce-qualification"></a>
### Reproduce qualification

- [x] Run `make`, `make check-hydro-sources`, `make check` and `make check-full` on the candidate. Follow [offline qualification](docs/qualification.md) and [release packaging](docs/release-packaging.md). Compare two clean builds and smoke-test the unpacked tools and README outside the source tree. Publish the report, performance comparisons and explicit hardware gaps with the release.
