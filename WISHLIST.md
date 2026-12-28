# Sapphire: release 2.0, then verify the compiler

> Abstract notation, never machine behavior.

| Milestone | Decision | Required evidence |
|---|---|---|
| [9. Release engineering](#9-release-engineering) | Can we ship Sapphire 2.0? | Reproducible qualification, fresh performance results and identical release artifacts. |
| [10. Self-verifying compiler](#10-self-verifying-compiler) | Did the compiler preserve the program? | Independent execution oracles, minimized regressions and source-to-machine proofs with explicit coverage. |
| [11. Verification closure](#11-verification-closure) | Can we reproduce a verdict and safely act on it? | Rebuilt Unown, one diagnostic record and replayable, proof-gated repairs. |

Milestone 9 qualifies the existing default path. Do not hold 2.0 for new proof capabilities in 10 or 11. A wrong result or unsound proof found during qualification **does** block release. Keep completed work in the [migration guide](docs/sapphire-2.0-migration.md), [seed provenance](docs/milestone7-seed-provenance.md) and [downstream matrix](docs/milestone8-downstream.md).

## Invariants

- Preserve exact bytes, relocations, alignment and placement at the same layout. Never insert instructions into native blocks. For typed code, preserve observable behavior, ABI, declared machine budgets and proof boundaries.
- Keep offline builds independent of installed Hydro, external solvers and generated assembly companions. Handwritten assembly remains a first-class input. Verification must not change emitted code.
- Report what ran. Cross-building is not execution, a bounded check is not a proof, and a matching digest is not semantic equivalence. Record skips, assumptions, unsupported operations and exhausted budgets separately.
- Close each item with a revision, replay command and evidence. For every defect, record whether Sapphire could reject it, VAPOR could generate it and Defogger could observe it. Add the smallest durable regression at the appropriate layer and track any remaining detection gap.

## 9. Release engineering

**Goal:** another maintainer can qualify the same candidate from pinned inputs, reproduce the archives and explain every performance delta.

**Engineering checkpoint closed; Sapphire 2.0 publication blocked.** The [reference run](docs/benchmarks/milestone9/README.md) reproduced all six archives but failed [qualification](docs/qualification.md). Before tagging, resolve the pinned Unown build and required suite failures, then repeat qualification and [package verification](docs/release-packaging.md) on the same clean revision. Timing goals guide further optimization; they are not release cutoffs.

### 9.1 Reproduce qualification

- [x] Map the exit criteria for milestones 1-8 to executable checks in `tools/run_suites.py`. Give qualification one entry point and a machine-readable report: source and seed digests, tools, host, target, commands, outcomes and artifact hashes. Fail on missing required results, not just nonzero exits.
- [x] Start from a clean source distribution, empty caches and no network. Verify `bootstrap/SHA256SUMS` and Stage-1 == Stage-2 on `sysv_x64`, `aapcs64` and `darwin_a64`. Rebuild the full compiler with `make sapphire-noverify`'s output to exercise the independent bootstrap path.
- [x] Run `make check-hydro-sources`, `bash tests/test_milestone8_offline.sh`, `make check` and `make check-full`. Pin and stage external fixtures separately before going offline. Distinguish required jobs from hardware-specific coverage and name every unavailable device or consumer.
- [x] Build the corpus for all six ABIs. Run representative binaries on native x86-64 and native or emulated AArch64. Compare exact regions against a pinned reference and typed programs against expected outputs, ABI, cost and proof status. Repeat with warm caches and different worker counts.
- [x] Refresh the downstream matrix at pinned revisions. Exercise real mixed projects, JITs, shader output, shared layouts and boot images. Publish the remaining [assembly inventory](docs/milestone8-inventory.md), migration steps and known [verification limits](docs/sapphire-2.0-verification.md).

### 9.2 Measure before optimizing

Run `python3 tools/bench_milestone5.py --runs 30`. The table below is historical (`30048567`, Ryzen 9 7950X, Linux `sysv_x64`). Use the [six-workload measurements](docs/benchmarks/milestone9/README.md) for current comparisons, including the multi-module baseline.

| Workload | Historical median | Target median |
|---|---:|---:|
| Unchanged GLYF, fresh CLI, warm cache | 4.529 ms | <5 ms |
| Private leaf edit through executable, small fixture | 1.087 ms | <10 ms |
| Multi-module, non-inlined leaf size change, `--no-image-cache` | Not recorded | <10 ms |
| Warm single-function diagnostics | 0.039 ms | <5 ms |
| Clean GLYF through final image, `--no-cache` | 40.494 ms | <25 ms |
| One clean compiler self-build, `--no-cache` | 143.576 ms | <100 ms |

- [x] Validate the harness against current canonical inputs. Check executable behavior and diagnostics outside the timed interval. For edits, alternate distinct outputs and verify the changed program actually ran. Count startup, I/O, layout and image writing where applicable; do not time a two-stage bootstrap as one self-build.
- [x] Measure the pre-optimization revision and candidate on the same reference host. Publish raw samples, revision, hardware, OS, ABI, profile, workers, cache state, run count, median, p95, peak RSS, output size and work counters. Explain workload changes before comparing numbers.
- [x] Profile the two clean builds separately. Report user-cycle samples by compiler phase and distinguish them from end-to-end timings that include kernel I/O. Optimize measured bottlenecks one at a time. Rerun all six workloads and correctness checks after each change; do not buy a cold win with stale reuse, weaker checks or a warm regression.

### 9.3 Ship Sapphire 2.0

- [x] Reconcile `version.toml`, CLI identity, release notes, package metadata and archive names. Document compatibility, removed paths, supported hosts, trust boundaries and unresolved limitations.
- [ ] After bootstrap qualification, run `make release VERSION=v2.0.0` in two independent clean build trees. Compare archive hashes and unpacked contents, then smoke-test the packaged binaries outside the checkout. Publish checksums, provenance, qualification report and benchmark data alongside the tagged artifacts.

**Release decision:** a second maintainer must reproduce the required passes and archive hashes from the candidate revision. Publish all six validated medians, including misses. Tag and publish the qualified revision, not a later rebuild from a moving branch.

## 10. Self-verifying compiler

**Goal:** catch a miscompile even when the compiler builds itself and two backends agree. Use independent execution to find failures and translation validation to establish equivalence within a documented model.

### 10.1 Generate, compare and minimize

- [ ] Extend `tests/test_vapor_hydro_diff.sh` rather than starting a second generator. Generate well-typed, terminating programs with defined semantics and an independent reference evaluator. Bias cases toward signed boundaries, casts, aliasing, spills, register overlap, calls, loops, `defer`, inlining and module edits. Keep invalid-input diagnostic tests separate.
- [ ] Compare reference results with `none`, `safe` and `max` optimization, clean and incremental builds, and native x86-64 versus AArch64 execution. Compare return values, visible memory, traps and preserved registers, not only a final hash. Build all six ABIs and identify which were executed.
- [ ] Extend existing delta reduction across modules, functions, control flow, expressions, types and inputs. Preserve defined behavior and the original failure signature: a parse error cannot replace a wrong result. Save the original and reduced sources, seed, compiler identity, flags, expected and actual observations, emitted bytes and one replay command outside temporary storage.
- [ ] Run a deterministic regression corpus in `check` and broader rotating seeds in `check-full`. Promote minimized failures to permanent cases. Measure feature combinations reached and injected faults detected, not just programs generated.

### 10.2 Validate emitted code and expand proofs

- [ ] Inventory `--trans-val`, `--opt-equiv`, `--equiv` and `--profile verified` by operation, target and routine. Track total eligible routines and outcomes, including unsupported and timed-out cases. Prevent coverage gains from silently shrinking the denominator.
- [ ] Compare the pre-optimization specification with independently decoded final bytes. Cover branch joins, spills and reloads, partial-width writes, overlapping memory, call effects, stack restoration and trap behavior. Mutate emitted instructions to demonstrate that the validator detects each modeled error.
- [ ] Expand loop invariants, call summaries and memory proofs on real compiler and standard-library routines. Grow `tests/test_vapor_proof.sh` with positive proofs and faulty bodies that must produce replayable witnesses. Reject new assumptions, vacuous preconditions and bounded substitutes for required proofs.
- [ ] Add FP and SIMD support operation by operation, specifying rounding, NaNs, signed zero and lane behavior before accepting proofs. Keep unmodeled instructions `UNPROVEN`. Cross-check representative obligations with an independent solver without making it an offline build dependency.

**Exit test:** inject a wrong-code mutation into a covered lowering. The differential suite finds it, reduces it and replays it from a clean checkout. Translation validation rejects the faulty bytes and proves the corrected case. Publish the six-ABI coverage matrix, surviving mutants and unsupported cases; require every designated positive and negative control to pass.

## 11. Verification closure

**Goal:** reproduce the solver from source, follow a finding from source to machine state and accept a repair only when the original obligation still holds.

### 11.1 Rebuild embedded Unown

- [ ] Extend `tools/sync_unown_snapshot.sh` and `make check-unown-snapshot` beyond L0 reconstruction and pinned L1 input/output checks. Pin the complete producer, source closure, build flags and transformation steps needed to regenerate embedded L1 from source offline.
- [ ] Use the solver-disabled bootstrap path to avoid relying on the solver being rebuilt. Regenerate in two clean directories, compare embedded regions and solver identity byte-for-byte, and reject stale, missing or modified inputs. Keep regeneration separate from explicitly reviewing and updating pins.
- [ ] Replay known satisfiable, unsatisfiable and budget-exhaustion cases. Validate concrete models, cross-check selected obligations independently and test snapshot drift. Document what remains trusted: reproducibility alone does not prove solver correctness.

### 11.2 Unify diagnostics and replay

- [ ] Define one versioned finding record for `check`, `advise`, `fix`, `serve`, VAPOR and Defogger. Separate stable rule and obligation identity from run-specific addresses. Carry source spans, target, build and solver identities, assumptions, proof status, bounds, witness and emitted byte ranges where available.
- [ ] Render CLI, JSON and editor output from that record. Test that each surface preserves severity, location, proof strength and failure reason. Distinguish a concrete counterexample from an unsupported operation or timeout; never invent a witness.
- [ ] Turn a minimized case or solver model into a replay fixture with explicit inputs and expected observations. Map it through source provenance to register and memory assertions in Defogger or a KTR trace. Reject stale binaries and report the first divergence between model and execution.

### 11.3 Repair against the original obligation

- [ ] Feed reproduced witnesses into `fix` as regression inputs. Show the proposed diff, affected targets and evidence before writing. If intent is ambiguous or the witness cannot be reproduced, report the finding without changing source.
- [ ] Rebuild and replay the witness, rerun affected proofs and differential cases, and compare against the original contracts, assumptions, exact regions and machine budgets. Reject weakened postconditions, stronger preconditions, extra trust, proof downgrades and unrelated changes. Passing one witness is not a proof.
- [ ] Extend `tests/test_vapor_fix.sh` with stale evidence, partial failures and multi-file edits. Apply accepted changes transactionally, restore originals on failure and require a second run to produce no diff. Save accepted witnesses as durable regressions.

**Exit test:** from a clean offline checkout, regenerate Unown and reproduce a known failure with the same obligation identity in the CLI, server and binary trace. Apply a supported repair, replay the original witness and re-prove the unchanged obligation on affected targets. A second run is clean. A tampered snapshot, stale trace or contract-weakening repair must fail without modifying the checkout.
