# Documentation inventory and task baseline

At `b9225b0ecf15ff23d678065744a71e766d978241`, **151 tracked documents** contain **4,068,612 bytes**, **77,162 lines**, **380,946 words** and **1,019,116 estimated tokens**. Of 331 internal Markdown link occurrences, **9 fail** (7 distinct missing files; no additional missing anchors on existing files). These are proposed actions, not completed migrations.

| Standard | Files | Editorial rule |
| --- | ---: | --- |
| readme | 12 | Audience, short pitch, one next step |
| agent_skill | 10 | Local constraints, triggers and shortest safe recipes |
| technical_doc | 78 | Factual task or reference; retain legal text verbatim |
| historical | 51 | Preserve results, provenance and release context verbatim |

## Task inputs before editing

Each row counts root `AGENTS.md` plus the listed subtree guides (directory names), activated `skills/<name>/SKILL.md` and full lookups, once per distinct path. Lookup names without a directory are under `docs/`. These are explicit cold-context budgets, not observed chat usage. Bifrost includes the Hydro authoring rule as well as the entire native driver chain. VAPOR and release use the Sapphire skill, not hypothetical dedicated skills.

| Task | Subtree guides | Skills | Lookups | Estimated tokens |
| --- | --- | --- | --- | ---: |
| Sapphire: build, check and fix compiler assembly | src | sapphire | assembly-guidance.md | 13200 |
| Hydro: author, build and link an FFI export | tools/hydro | hydro | hydro-language.md, link-plan.md | 24624 |
| std: find and consume a library API | std | sapphire | std/README.md | 9328 |
| Bifrost: render 2D/3D with shaders and CPU/GPU drivers | std, std/bifrost, std/bifrost/drivers, tools/hydro | hydro, sapphire | bifrost.md, hydro-shaders.md | 24289 |
| VAPOR: replay a fuzz case, prove and check | none | sapphire | fuzzing.md, formal-verification.md, testing.md | 11428 |
| Defogger: disassemble, trace, patch and debug | tools/defogger | defogger | tools/defogger/README.md, defogger/ktr-format.md | 13163 |
| Release: make, update-bootstrap, qualify and package | none | sapphire | bootstrap/README.md, qualification.md, release-packaging.md | 9410 |

## Before vs. After Token-per-Task Comparison

The same seven routes above, using `--tokenizer estimate` at `b9225b0e` and again with the task inputs at `e6a82b18`. Each row includes inherited guides, activated skills and full lookups. Savings measure fewer estimated input tokens, not elapsed time or retries.

| Workflow | Before | After | Tokens saved | Reduction |
| --- | ---: | ---: | ---: | ---: |
| Sapphire | 13200 | 10857 | 2343 | 17.8% |
| Hydro | 24624 | 22449 | 2175 | 8.8% |
| std | 9328 | 3891 | 5437 | 58.3% |
| Bifrost | 24289 | 21068 | 3221 | 13.3% |
| VAPOR | 11428 | 9477 | 1951 | 17.1% |
| Defogger | 13163 | 7720 | 5443 | 41.4% |
| Release | 9410 | 7404 | 2006 | 21.3% |

With `sapphire`, `hydro` and `defogger` built on Linux x86-64, `bash tests/test_docs_reader_journey.sh` found **0 broken internal links or anchors in 372 checks** and all four documentation files referenced by the packaging guide. Outside the checkout, both README execution paths printed `Hello, Sapphire!` with a final newline. Static checking reported zero findings; the solver proved the `write_status` subtraction. All three help commands, the `write_all` API lookup, Hydro check and compilation, strict checks of the generated assembly on both Linux ABIs and Defogger inspection of the x86-64 ELF passed.

**Distribution drift:** At `sharkkhq/sapphire-skills` commit `80c8d807fb5fb5011c90f7e071c7b3b98a688792`, all three published `skills/<name>/SKILL.md` files matched the installed Gemini copies byte-for-byte, but none matched this checkout. Drift is reported separately from recipe failures. Set `CHECK_REMOTE_SKILLS=1` for a read-only GitHub comparison; the default checks installed copies only and needs no network.

### Reproduction and scope

Run `python3 tools/doc_token_baseline.py --tokenizer estimate --json` before and after, comparing `tasks` by name and checking `inputs` for changed routes. Run `python3 tools/doc_token_baseline.py --check` for source lines and a nonzero exit on broken links. Default tokenization uses `cl100k_base` if tiktoken is installed; pin the same method on both sides. Here the per-file estimate is `max(ceil(bytes/4), ceil(4*words/3))`, summed after rounding. Bytes are raw UTF-8, lines count LF plus a final unterminated line, words split on whitespace. No chat framing, source code, tool output or retries are included. Require successful clean-checkout and standalone recipes before accepting savings.

The scanner uses `git ls-files -z` and working-tree bytes. This snapshot predates the report itself; once tracked it is an additional document in live runs. To repeat this snapshot, run the script from `tools/` in a clean checkout of the revision above with the script untracked. Scope: 118 Markdown files anywhere, 31 JSON artifacts under `docs/`, and two license texts. This includes 125 files under `docs/`, all 13 READMEs (the benchmark index is historical), seven agent guides and three skills. No separate guides under `examples/` or skills outside `skills/` were tracked. Example sources, differential `.spec` test inputs, debugger golden `.txt` outputs, manifests and checksums are not prose documents. Tracked code, data and directories are still valid link targets.

## Audit queue at the pre-rewrite baseline

### Links and anchors (3.4, 3.7)

- `docs/README.md:83`: remove the link to `defogger/gui.md`; route to supported debugger interfaces. `std/README.md:42`: replace `font/glyf.asm` with `font/glyf.hydro`.
- `docs/rdna2-feature-audit.md`: line 36 links to `std/gpu/amd/{gfx,compute,rdna}.asm` and `std/gpu/shader_ir.asm`; lines 47 and 55 repeat `gfx.asm` (the latter with `#L1867`); line 70 links `std/gpu/amd/pm4_verify.asm`. Keep the snapshot intact. Supply a revision-pinned reading path or companion errata pointing to the corresponding `.hydro` modules; re-locate symbols rather than copying old line numbers.
- The scan checks local inline links, images and reference definitions outside fenced examples against Git paths, heading slugs, explicit IDs and source line ranges. A reachable line is not proof the symbol still lives there. External URLs, CLI examples and prose paths are not part of the link count. Keep historical failures visible to CI until a preservation-aware resolution exists.

### Commands, imports and reader paths (3.2–3.5)

- `README.md`: the GPU list omits CPU, Intel, Apple and NVIDIA options in `./sapphire --help-all`. Replace the flag catalog and repository tour with a tested run and output. Reconcile the solver setup paragraph and `docs/formal-verification.md:78` with the embedded default and external overrides in `docs/sapphire-2.0-verification.md`. Keep proof qualifications explicit.
- `docs/hydro-shaders.md:3` calls shaders unimplemented. Reconcile the language roadmap and comparison with implemented graphics stages and direct builds. `skills/hydro/SKILL.md:19` exports assembly before checking; check the Hydro root directly. Retain `hydro compile` only for intentional export. Remove stale warning workarounds in the root guide and skill after the specs agree.
- Check migrated imports with `./sapphire inspect api` and `std/manifest.toml`, notably `parse`, `json`, `alloc/growth`, `font/glyf`, shader IR and Bifrost scene/setup. Do not replace handwritten assembly or the virtual `std/gpu/backend.asm` selector. Distinguish historical examples in migration and downstream reports from current recipes.
- `std/README.md:38` lists 11 draw2d modules; Git tracks 12 `.hydro` files there. Do not claim removal yet. At cutover, update the root and std guide catalogs, SIMD and VEX references; link the tested Bifrost migration from std, Bifrost and new release guidance without altering the freeze baseline.
- `AGENTS.md:39,58`, `skills/defogger/SKILL.md:44` and `tools/defogger/README.md:279` still advertise GUI paths after Studio removal. Check old standalone `defogger-*` recipes against `./defogger --help` and available build targets, not just renamed binaries.

### Skill distribution and verification (3.5–3.7)

`sharkkhq/sapphire-skills` is the sync target. Published parity and standalone success are not established by this local snapshot. Compare all three relative paths and contents against a pinned published revision, then run each recipe outside the checkout. `tools/build_release.sh` copies the skills tree but only four docs pages (index, packaging, migration and verification); `tools/verify_release.py` explicitly requires the Sapphire skill. Check Hydro and Defogger too, and provide reachable references for the packaged index rather than assuming the source tree exists.

Sapphire can check extracted imports, snippets and contracts, not Markdown navigation. VAPOR can compare recipe results across targets and preserve failing seeds. Defogger can confirm emitted code and trace claims, not stale prose or package contents. Use link and archive checks for those gaps.

## File decisions

`archive` means label and retain in place, not delete. `merge` requires a canonical destination before removing duplicates. `regenerate` requires fresh evidence, never overwriting historical measurements.

| Path | Category | Lines | Bytes | Baseline tokens | Disposition | Rationale and next action |
| --- | --- | ---: | ---: | ---: | --- | --- |
| `AGENTS.md` | agent_skill | 72 | 9988 | 2497 | rewrite | Keep universal safety and routing; drop GUI and repeated command catalogs. |
| `README.md` | readme | 320 | 15228 | 3807 | rewrite | Lead with one runnable build and expected output; move flag lists to reference. |
| `RELEASE_NOTES.md` | historical | 25 | 3683 | 921 | archive | Retain 2.0 compatibility and trust statements; publish later migration separately. |
| `WISHLIST.md` | technical_doc | 64 | 11622 | 2906 | verify | Cross-check open gates and qualification anchor before closing work. |
| `bootstrap/README.md` | readme | 28 | 1471 | 368 | verify | Rehearse golden checksums, host selection and fixed-point promotion. |
| `docs/README.md` | readme | 98 | 6891 | 1723 | rewrite | Route build/check/render/debug tasks; retire GUI link and stale parse paths. |
| `docs/abi-profiles.md` | technical_doc | 315 | 27263 | 6816 | rewrite | Check profile examples against inspect abi; migrate SHA and storage module paths. |
| `docs/assembly-guidance.md` | technical_doc | 212 | 30273 | 7569 | verify | Exercise advice tiers and refusal cases with check and fix. |
| `docs/async-file.md` | technical_doc | 152 | 7736 | 1934 | verify | Test ownership, abandonment and copy rules against async jobs. |
| `docs/atomic-file.md` | technical_doc | 45 | 2678 | 670 | rewrite | Correct fmt module dependency and exercise publish/delete failure paths. |
| `docs/bare-metal-assembly.md` | technical_doc | 223 | 23039 | 5760 | verify | Compare grammar examples and option forms with the assembler and help. |
| `docs/benchmarks/milestone9/1597fa5c-profile.json` | historical | 201 | 3756 | 939 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/1597fa5c.json` | historical | 3816 | 109858 | 27465 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/15aa09a7-before.json` | historical | 1364 | 40549 | 10138 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/15aa09a7-j4-before.json` | historical | 185 | 5577 | 1395 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/15aa09a7-j4.json` | historical | 185 | 5550 | 1388 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/15aa09a7-profile.json` | historical | 199 | 3730 | 933 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/15aa09a7.json` | historical | 1364 | 40628 | 10157 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/165f5c03-profile.json` | historical | 1 | 1927 | 482 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/165f5c03.json` | historical | 1 | 63605 | 15902 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/1e9b5fb9-profile.json` | historical | 1 | 1862 | 466 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/1e9b5fb9.json` | historical | 1 | 61900 | 15475 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/1fff16c1-profile.json` | historical | 1 | 1856 | 464 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/1fff16c1.json` | historical | 1 | 61904 | 15476 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/53af1491-profile.json` | historical | 1 | 1867 | 467 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/53af1491.json` | historical | 1 | 61823 | 15456 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/648050dc.json` | historical | 3816 | 109916 | 27479 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/7c5db156-profile.json` | historical | 199 | 3721 | 931 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/7c5db156.json` | historical | 3816 | 110119 | 27530 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/97647a71.json` | historical | 1 | 63706 | 15927 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/README.md` | historical | 51 | 7709 | 1928 | archive | Preserve milestone 9 comparison narrative with revision and host context. |
| `docs/benchmarks/milestone9/c014a34b.json` | historical | 3816 | 110146 | 27537 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/c7b325b9.json` | historical | 1 | 63638 | 15910 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/cold-glyf.md` | historical | 24 | 2542 | 636 | archive | Preserve milestone 9 comparison narrative with revision and host context. |
| `docs/benchmarks/milestone9/cold-profile.md` | historical | 209 | 20682 | 5171 | archive | Preserve milestone 9 comparison narrative with revision and host context. |
| `docs/benchmarks/milestone9/cold-self.md` | historical | 50 | 5933 | 1484 | archive | Preserve milestone 9 comparison narrative with revision and host context. |
| `docs/benchmarks/milestone9/ed3073ae-before.json` | historical | 1364 | 40581 | 10146 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/ed3073ae.json` | historical | 1364 | 40456 | 10114 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/f4792e08-before.json` | historical | 1364 | 40582 | 10146 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/f4792e08-profile.json` | historical | 199 | 3742 | 936 | archive | Preserve milestone 9 cycle profile with revision and host context. |
| `docs/benchmarks/milestone9/f4792e08.json` | historical | 3816 | 109919 | 27480 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/benchmarks/milestone9/fb400a7c.json` | historical | 1 | 61887 | 15472 | archive | Preserve milestone 9 workload samples with revision and host context. |
| `docs/bifrost.md` | technical_doc | 170 | 28963 | 7241 | rewrite | Add tested draw2d migration and distinguish CPU from native feature coverage. |
| `docs/corphish-spec.md` | technical_doc | 191 | 15757 | 3940 | rewrite | Update corphish, rANS and transform paths; preserve wire vectors. |
| `docs/defogger/LANES.md` | technical_doc | 63 | 6846 | 1712 | merge | Move current shared-host and GPU safeguards to tools/defogger/AGENTS.md; preserve incident history. |
| `docs/defogger/ROADMAP.md` | historical | 163 | 17061 | 4266 | archive | Retain completed wave chronology; track remaining backlog separately. |
| `docs/defogger/allocation.md` | technical_doc | 176 | 9012 | 2253 | verify | Replay allocation measurement and confirm endpoint failure policy. |
| `docs/defogger/architecture.md` | technical_doc | 954 | 104135 | 26034 | verify | Separate original design assumptions from current unified debugger layout. |
| `docs/defogger/contracts-runtime.md` | technical_doc | 75 | 9358 | 2340 | rewrite | Check standalone defogger-check examples against supported contract entry points. |
| `docs/defogger/defogger-format.md` | technical_doc | 372 | 22724 | 5681 | verify | Compare sidecar fields and version handling to reader and writer. |
| `docs/defogger/differential.md` | technical_doc | 52 | 6095 | 1524 | rewrite | Replace legacy defogger-diff recipes with tested unified invocations. |
| `docs/defogger/gpu-breakpoints.md` | technical_doc | 73 | 10959 | 2740 | verify | Distinguish supported stop modes and hardware prerequisites. |
| `docs/defogger/gpu-capture.md` | technical_doc | 69 | 7043 | 1761 | rewrite | Reconcile capture CLI and trace events with the unified debugger. |
| `docs/defogger/gpu-graphics.md` | technical_doc | 68 | 7944 | 1986 | verify | Check pipeline decoding against recorded packet fixtures. |
| `docs/defogger/gpu-perf.md` | technical_doc | 163 | 18992 | 4748 | rewrite | Update compute import and standalone profiler names; retain display restrictions. |
| `docs/defogger/gpu-replay.md` | technical_doc | 61 | 5947 | 1487 | verify | Confirm replay input format and differential result semantics. |
| `docs/defogger/gpu-waves.md` | technical_doc | 226 | 29256 | 7314 | verify | Validate wave terminology and device prerequisites against fixtures. |
| `docs/defogger/gpu.md` | technical_doc | 94 | 8992 | 2248 | rewrite | Remove GUI timeline claims; route to supported GPU subcommands. |
| `docs/defogger/kdp.md` | technical_doc | 248 | 19273 | 4819 | verify | Match packet framing and feature negotiation to protocol fixtures. |
| `docs/defogger/khd.md` | technical_doc | 235 | 12523 | 3131 | verify | Check schema examples against gpu-specgen outputs. |
| `docs/defogger/kscript.md` | technical_doc | 172 | 12658 | 3165 | verify | Run expression examples and check predicate limits. |
| `docs/defogger/ktr-format.md` | technical_doc | 265 | 16813 | 4204 | verify | Compare KTR and index versions with trace readers. |
| `docs/defogger/memory.md` | technical_doc | 101 | 11212 | 2803 | verify | Check memory view commands and unavailable-range behavior. |
| `docs/defogger/native-replay.md` | technical_doc | 125 | 20183 | 5046 | rewrite | Reconcile defogger-rr invocation and host requirements with live help. |
| `docs/defogger/perf.md` | technical_doc | 123 | 12903 | 3226 | rewrite | Replace standalone perf recipes with current capture and export syntax. |
| `docs/defogger/portable-x86-decode.md` | technical_doc | 82 | 4909 | 1228 | rewrite | Resolve SemIR path and verify decode examples against x86 fixtures. |
| `docs/defogger/record-replay.md` | technical_doc | 128 | 12201 | 3051 | verify | Distinguish recorded trace playback from native reverse execution. |
| `docs/defogger/research/cpu-debug.md` | historical | 834 | 105046 | 26262 | archive | Preserve pre-implementation findings; distinguish host evidence from current support. |
| `docs/defogger/research/gpu-hw-tracing.md` | historical | 553 | 75718 | 18930 | archive | Preserve pre-implementation findings; distinguish host evidence from current support. |
| `docs/defogger/research/gpu-live.md` | historical | 552 | 37271 | 9318 | archive | Preserve pre-implementation findings; distinguish host evidence from current support. |
| `docs/defogger/research/sapphire-internals.md` | historical | 553 | 64202 | 16051 | archive | Preserve pre-implementation findings; distinguish host evidence from current support. |
| `docs/defogger/rsp.md` | technical_doc | 61 | 6461 | 1616 | verify | Check supported packet subset and connection examples. |
| `docs/defogger/tui.md` | technical_doc | 133 | 9845 | 2462 | rewrite | Replace standalone TUI launch with unified command and check keys. |
| `docs/defogger/windows-debug.md` | technical_doc | 109 | 6140 | 1535 | verify | Validate WOW64 prerequisites and attach examples on Windows. |
| `docs/detached-process.md` | technical_doc | 96 | 4657 | 1165 | verify | Compare Linux and Windows lifecycle guarantees with VM fixture. |
| `docs/draw2d-freeze-baseline.md` | historical | 231 | 22415 | 5604 | archive | Preserve pre-cutover export layouts and call-site counts verbatim. |
| `docs/ds-heap.md` | technical_doc | 193 | 8694 | 2174 | rewrite | Update heap import and run caller-backed stable-order example. |
| `docs/exe-v1-format.md` | technical_doc | 392 | 29293 | 7324 | rewrite | Reconcile EXE1 paths and emit syntax with CLI; retain wire invariants. |
| `docs/formal-verification.md` | technical_doc | 117 | 6914 | 1729 | rewrite | Correct solver default and compare proof outcome definitions. |
| `docs/fuzzing.md` | technical_doc | 56 | 5766 | 1442 | verify | Match targets to sapphire_fuzz --list and reproduce seeded replay. |
| `docs/glyf-v3.md` | technical_doc | 307 | 19640 | 4910 | rewrite | Update font, codec and VEX module paths; run interchange fixtures. |
| `docs/gui-profile.md` | technical_doc | 46 | 2787 | 697 | verify | Validate named GUI entry builds independently of removed debugger Studio. |
| `docs/hydro-complexity-audit.md` | historical | 209 | 13475 | 3369 | archive | Preserve language design tradeoffs as rationale, not current syntax. |
| `docs/hydro-language.md` | technical_doc | 882 | 64804 | 16201 | rewrite | Recheck implementation roadmap, FFI contracts and arena imports. |
| `docs/hydro-shaders.md` | technical_doc | 405 | 29147 | 7287 | rewrite | Remove obsolete status banner; exercise vertex, fragment and compute examples. |
| `docs/hydro-vs-assembly.md` | technical_doc | 920 | 31456 | 7864 | merge | Move validated paired examples into hydro-language; retire assembly-first advice. |
| `docs/i386-async-file.md` | technical_doc | 97 | 7974 | 1994 | verify | Confirm 32-bit job layout and asynchronous file limits. |
| `docs/i386-heap.md` | technical_doc | 204 | 10641 | 2661 | verify | Match 32-bit heap layout and alignment to ABI tests. |
| `docs/i386-lock.md` | technical_doc | 234 | 11799 | 2950 | verify | Validate 32-bit lock semantics and required host support. |
| `docs/i386-net.md` | technical_doc | 139 | 6713 | 1679 | verify | Exercise supported 32-bit socket calls on qualified hosts. |
| `docs/i386-proc.md` | technical_doc | 114 | 4911 | 1228 | verify | Check process entry and exit semantics on 32-bit targets. |
| `docs/intel-gpu-architecture.md` | technical_doc | 117 | 15537 | 3885 | verify | Separate hardware blueprint from available Intel lowerers; check EU paths. |
| `docs/isa-coverage/a64-base.md` | technical_doc | 124 | 13024 | 3256 | regenerate | Refresh a64-base coverage from the ISA audit and compare oracle results. |
| `docs/isa-coverage/a64-fpsimd.md` | technical_doc | 109 | 12781 | 3196 | regenerate | Refresh a64-fpsimd coverage from the ISA audit and compare oracle results. |
| `docs/isa-coverage/x86-gp.md` | technical_doc | 119 | 17896 | 4474 | regenerate | Refresh x86-gp coverage from the ISA audit and compare oracle results. |
| `docs/isa-coverage/x86-simd.md` | technical_doc | 966 | 42164 | 12451 | regenerate | Refresh x86-simd coverage from the ISA audit and compare oracle results. |
| `docs/json-and-parse.md` | technical_doc | 69 | 6059 | 1515 | rewrite | Replace retired parse, JSON and float formatter paths with canonical APIs. |
| `docs/lexer-toml-fastpath.md` | historical | 97 | 5571 | 1393 | archive | Preserve measured lexer and TOML optimization results with workload context. |
| `docs/link-plan.md` | technical_doc | 215 | 11467 | 2867 | rewrite | Check unicode import and exercise direct Hydro roots and reports. |
| `docs/material-and-gltf.md` | technical_doc | 89 | 7962 | 1991 | rewrite | Update scene and math imports; verify GLB and material examples. |
| `docs/mex-spec.md` | technical_doc | 208 | 20420 | 5105 | rewrite | Update mesh, texture and SPK references; preserve binary layouts. |
| `docs/milestone6-baseline-l1.json` | historical | 654 | 22792 | 5698 | archive | Preserve milestone 6 baseline l1 evidence; keep revision-specific data intact. |
| `docs/milestone6-inventory.json` | historical | 17434 | 471069 | 117768 | archive | Preserve milestone 6 inventory evidence; keep revision-specific data intact. |
| `docs/milestone6-inventory.md` | historical | 543 | 64873 | 16219 | archive | Preserve milestone 6 inventory evidence; keep revision-specific data intact. |
| `docs/milestone7-inventory.json` | historical | 2218 | 61013 | 15254 | archive | Preserve milestone 7 inventory evidence; keep revision-specific data intact. |
| `docs/milestone7-inventory.md` | historical | 144 | 16827 | 4207 | archive | Preserve milestone 7 inventory evidence; keep revision-specific data intact. |
| `docs/milestone7-seed-provenance.md` | historical | 33 | 4052 | 1013 | archive | Preserve milestone 7 seed provenance evidence; keep revision-specific data intact. |
| `docs/milestone8-downstream.md` | historical | 161 | 11188 | 2797 | archive | Preserve milestone 8 downstream evidence; keep revision-specific data intact. |
| `docs/milestone8-inventory.json` | historical | 6632 | 211861 | 52966 | archive | Preserve milestone 8 inventory evidence; keep revision-specific data intact. |
| `docs/milestone8-inventory.md` | historical | 180 | 13283 | 3321 | archive | Preserve milestone 8 inventory evidence; keep revision-specific data intact. |
| `docs/packages.md` | technical_doc | 101 | 3528 | 882 | verify | Test scoped resolution and transitive diagnostics from a clean project. |
| `docs/portable-assembly.md` | technical_doc | 270 | 39300 | 9825 | rewrite | Refresh GPU and math paths and cross-check portable examples. |
| `docs/portable-gpu-shaders.md` | technical_doc | 158 | 20756 | 5189 | rewrite | Replace migrated backend examples; distinguish virtual dispatch from concrete files. |
| `docs/portable-migration.md` | historical | 1507 | 173343 | 43336 | archive | Preserve completed work packages and historical contract counts. |
| `docs/qualification.md` | technical_doc | 66 | 7991 | 1998 | verify | Rehearse offline report gates; update old section number but retain anchor. |
| `docs/rdna2-feature-audit.md` | historical | 514 | 69869 | 17468 | archive | Keep device measurements and supply seven link corrections separately. |
| `docs/release-packaging.md` | technical_doc | 100 | 11026 | 2757 | verify | Check archive file lists and qualification steps; preserve Milotic experiment. |
| `docs/sapphire-2.0-migration.md` | technical_doc | 116 | 10402 | 2601 | verify | Test old-to-new commands; keep obsolete companions clearly marked retired. |
| `docs/sapphire-2.0-verification.md` | technical_doc | 167 | 11651 | 2913 | merge | Fold current solver and status rules into formal-verification; retain packaged entry point. |
| `docs/scene-snapshot-lsht.md` | technical_doc | 109 | 6326 | 1582 | verify | Check camera/environment snapshot layout against conformance files. |
| `docs/scoped-assembly-extensions.md` | technical_doc | 258 | 28139 | 7035 | verify | Assemble scope examples and test rejection boundaries. |
| `docs/simd-spec.md` | technical_doc | 157 | 15938 | 3985 | rewrite | Update migrated kernel and draw2d paths; retain IEEE and memory contracts. |
| `docs/spk-spec.md` | technical_doc | 209 | 12816 | 3204 | rewrite | Refresh SPK and SIDX module references; compare archive fixtures. |
| `docs/std-net-client.md` | technical_doc | 36 | 3293 | 824 | rewrite | Correct HTTP import and verify client setup with local fixtures. |
| `docs/std-net-overlay.md` | technical_doc | 21 | 4608 | 1152 | verify | Check overlay configuration and transport prerequisites against tests. |
| `docs/testing.md` | technical_doc | 169 | 15880 | 3970 | rewrite | Map tiers to current runner and include VAPOR replay and proof entry points. |
| `docs/tex-spec.md` | technical_doc | 273 | 18623 | 4656 | rewrite | Refresh texture codec and mip imports; retain TEX1 field definitions. |
| `docs/vex-v1-format.md` | technical_doc | 327 | 21277 | 5320 | rewrite | Update VEX and draw2d color references; verify compositing requirements. |
| `docs/vm-buffer.md` | technical_doc | 130 | 7001 | 1751 | rewrite | Refresh growth, arena and memory imports; check capacity failure semantics. |
| `docs/window-vm-hydro.md` | technical_doc | 56 | 3535 | 884 | verify | Run window example with explicit VM and display prerequisites. |
| `skills/defogger/SKILL.md` | agent_skill | 69 | 6138 | 1535 | rewrite | Drop Studio command; test minimal trace and patch recipe outside repo. |
| `skills/hydro/SKILL.md` | agent_skill | 43 | 5606 | 1402 | rewrite | Check Hydro directly and update Bifrost scene and setup imports. |
| `skills/sapphire/SKILL.md` | agent_skill | 70 | 7158 | 1790 | rewrite | Replace manifest catalog with focused build/check/fix triggers and success criteria. |
| `src/AGENTS.md` | agent_skill | 39 | 5374 | 1344 | rewrite | Retain compiler invariants and fixed-point checks; remove shared setup. |
| `std/AGENTS.md` | agent_skill | 33 | 4724 | 1181 | rewrite | Keep pin and layer rules; delegate module catalog to API queries. |
| `std/README.md` | readme | 120 | 15437 | 3860 | rewrite | Repair glyf link and draw2d count; lead with API discovery and migration. |
| `std/audio/whismur.md` | technical_doc | 32 | 5300 | 1325 | rewrite | Check canonical Whismur module and audio setup example. |
| `std/bifrost/AGENTS.md` | agent_skill | 21 | 3633 | 909 | rewrite | Keep renderer-specific state and CPU parity checks; route driver details locally. |
| `std/bifrost/drivers/AGENTS.md` | agent_skill | 8 | 1300 | 325 | verify | Preserve capability and live-device restrictions; check driver test commands. |
| `std/font/FONTS_LICENSE.txt` | technical_doc | 100 | 4748 | 1187 | verify | Preserve attribution verbatim and verify bundled font notices. |
| `tests/fixtures/net/stun/README.md` | readme | 56 | 3478 | 870 | verify | Check fixture regeneration and expected STUN records. |
| `tests/fixtures/tun/README.md` | readme | 21 | 1284 | 321 | verify | Check fixture setup and platform prerequisites for tunnel tests. |
| `third_party/unown/LICENSE` | technical_doc | 21 | 1065 | 267 | verify | Retain exact upstream terms and check redistribution inclusion. |
| `third_party/unown/README.md` | readme | 75 | 4108 | 1027 | verify | Compare vendored input provenance and checksums; avoid product copy. |
| `tools/defogger/AGENTS.md` | agent_skill | 21 | 2568 | 642 | rewrite | Keep debugger safety gates and local checks; absorb applicable lane rules. |
| `tools/defogger/README.md` | readme | 294 | 17137 | 4285 | rewrite | Lead with unified debug session and remove obsolete Wayland GUI layout. |
| `tools/defogger/arch/a64/README.md` | readme | 82 | 7114 | 1779 | verify | Check A64 decoder entry points and point to parity fixtures. |
| `tools/defogger/arch/gpu/README.md` | readme | 88 | 7888 | 1972 | verify | Confirm GPU decoder families and direct readers to packet fixtures. |
| `tools/defogger/arch/x86/README.md` | readme | 119 | 12521 | 3131 | verify | Match x86 decoder layout to portable decode guide. |
| `tools/hydro/AGENTS.md` | agent_skill | 30 | 6628 | 1657 | rewrite | Keep lowering and FFI pitfalls; distinguish optional export from normal builds. |
| `tools/hydro/README.md` | readme | 111 | 11191 | 2798 | rewrite | Lead with direct build; move detailed graph/cache behavior to language reference. |
