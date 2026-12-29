# Sapphire Documentation Index

Documents under `docs/`, grouped by topic. For library APIs, see [`../std/README.md`](../std/README.md).

## Language & ABI

- [bare-metal-assembly.md](bare-metal-assembly.md) — Sapphire bare-metal assembly specification, modules, regions, encoding, and CLI
- [link-plan.md](link-plan.md) — Opt-in transitive link plans (`link … as <image>`, `emit image.*`, `--link-report`)
- [packages.md](packages.md) — Scoped local packages, `[package]` entry points, transitive resolution, and diagnostics
- [portable-assembly.md](portable-assembly.md) — Portable CPU assembly (`do … end`), ABI roles, and zero-overhead constructs
- [portable-migration.md](portable-migration.md) — Portable assembly migration plan for `src/*.asm` and `std/gpu/*.asm`
- [abi-profiles.md](abi-profiles.md) — Assembly-time ABI profiles (`--target`), `abi.*` roles, aliases, and GPU profiles
- [scoped-assembly-extensions.md](scoped-assembly-extensions.md) — Scoped extensions for raw assembly
- [hydro-language.md](hydro-language.md) — Hydro language specification (CPU + GPU unified stack)
- [hydro-vs-assembly.md](hydro-vs-assembly.md) — Writing applications: Sapphire Assembly vs. Hydro
- [gui-profile.md](gui-profile.md) — Freestanding named Hydro GUI entry, cross-builds and executable layout qualification
- [hydro-complexity-audit.md](hydro-complexity-audit.md) — Hydro syntax and complexity audit

## Verification & Tooling

- [assembly-guidance.md](assembly-guidance.md) — `sapphire advise` guidance system, lint rules, contracts, and autofix tiers
- [formal-verification.md](formal-verification.md) — `sapphire prove` contracts, inline proofs, BMC, and cross-arch equivalence
- [fuzzing.md](fuzzing.md) — Pure-assembly fuzzer (`tools/sapphire_fuzz/`), targets, and CLI
- [testing.md](testing.md) — Testing and proving loop, suites, and test runner
- [qualification.md](qualification.md) — Offline release qualification entry point, fixtures and report
- [release-packaging.md](release-packaging.md) — Six-archive packaging, independent clean verification and provenance

## Standard Library & Formats

- [simd-spec.md](simd-spec.md) — Freestanding SIMD specification, CPU feature model, and IEEE-754 guarantees
- [json-and-parse.md](json-and-parse.md) — `std/parse.asm` scanner and RFC 8259 `std/json.asm`
- [material-and-gltf.md](material-and-gltf.md) — `.kmat` PBR material format and glTF 2.0 / GLB 2.0 library
- [spk-spec.md](spk-spec.md) — Sharkk Pak (`SPK1`) and `SIDX` binary container specification
- [tex-spec.md](tex-spec.md) — `TEX1` texture container specification
- [mex-spec.md](mex-spec.md) — `MEX1` / `MATS` mesh and material format specification
- [scene-snapshot-lsht.md](scene-snapshot-lsht.md) — Versioned camera and environment snapshot example and conformance fixtures
- [corphish-spec.md](corphish-spec.md) — Corphish (`CRPH`) multi-tier compression specification
- [vm-buffer.md](vm-buffer.md) — Checked capacity growth (`std/alloc/growth.asm`), L0 allocator memory layouts, and L2 page-backed VM buffer (`std/alloc/buffer_vm.asm`)

## GPU & Shaders

- [portable-gpu-shaders.md](portable-gpu-shaders.md) — `shader ... end`, ShaderIR, and multi-GPU lowering backends
- [hydro-shaders.md](hydro-shaders.md) — Hydro shader language specification (vertex/fragment/compute)
- [rdna2-feature-audit.md](rdna2-feature-audit.md) — RX 6700 XT and Radeon 610M hardware, RADV capabilities and native Bifrost gaps
- [intel-gpu-architecture.md](intel-gpu-architecture.md) — Intel GPU architecture research blueprint (Gen4 → Xe3)

## Defogger Debugger

Core, formats, tooling, GPU debugging, and research for the freestanding debugger.

### Core & Architecture

- [defogger/architecture.md](defogger/architecture.md) — Freestanding debugger and execution-history architecture
- [defogger/ROADMAP.md](defogger/ROADMAP.md) — Defogger master plan
- [defogger/LANES.md](defogger/LANES.md) — Implementation lane rules
- [defogger/defogger-format.md](defogger/defogger-format.md) — Source provenance sidecar format
- [defogger/ktr-format.md](defogger/ktr-format.md) — KTR trace store and KIDX sidecar format
- [defogger/kdp.md](defogger/kdp.md) — KDP debug protocol specification
- [defogger/khd.md](defogger/khd.md) — KHD hardware description format
- [defogger/kscript.md](defogger/kscript.md) — Bounded scripting and predicate language
- [defogger/contracts-runtime.md](defogger/contracts-runtime.md) — Runtime contract validation (`defogger-check`)
- [defogger/differential.md](defogger/differential.md) — Differential debugging (`defogger-diff`)

### CPU Debugging & Record/Replay

- [defogger/perf.md](defogger/perf.md) — Performance capture, attribution, and export (`defogger-perf`)
- [defogger/record-replay.md](defogger/record-replay.md) — Record/replay and reverse debugging (M3)
- [defogger/native-replay.md](defogger/native-replay.md) — Native record/replay (`defogger-rr`) on AMD Zen 4

### GPU Debugging

- [defogger/gpu.md](defogger/gpu.md) — Unified GPU debugging guide
- [defogger/gpu-breakpoints.md](defogger/gpu-breakpoints.md) — Instruction-level breakpoints, single-step, and watchpoints
- [defogger/gpu-capture.md](defogger/gpu-capture.md) — GPU submission capture (`gpucap`)
- [defogger/gpu-graphics.md](defogger/gpu-graphics.md) — Graphics-pipeline debugging (`gpugfx`)
- [defogger/gpu-perf.md](defogger/gpu-perf.md) — GPU performance analysis (`gpuperf`)
- [defogger/gpu-replay.md](defogger/gpu-replay.md) — GPU submission replay and differential debugging (`gpureplay`)
- [defogger/gpu-waves.md](defogger/gpu-waves.md) — AMDKFD wave debugger

### Interfaces & Clients

- [defogger/tui.md](defogger/tui.md) — Terminal UI (`tools/defogger/ui/`)
- [defogger/gui.md](defogger/gui.md) — Wayland GUI (`tools/defogger/ui/gui_driver.asm`)
- [defogger/rsp.md](defogger/rsp.md) — GDB RSP client

### Research

- [defogger/research/cpu-debug.md](defogger/research/cpu-debug.md) — CPU-debugging engineering investigation
- [defogger/research/gpu-hw-tracing.md](defogger/research/gpu-hw-tracing.md) — GPU hardware tracing and debugging investigation
- [defogger/research/gpu-live.md](defogger/research/gpu-live.md) — Live GPU investigation on this host
- [defogger/research/sapphire-internals.md](defogger/research/sapphire-internals.md) — Defogger on Sapphire internals

## ISA Coverage

- [isa-coverage/x86-gp.md](isa-coverage/x86-gp.md) — x86 general-purpose (16/32/64-bit) ISA coverage ledger
- [isa-coverage/x86-simd.md](isa-coverage/x86-simd.md) — x86 floating-point and SIMD ISA coverage ledger
- [isa-coverage/a64-base.md](isa-coverage/a64-base.md) — AArch64 base (general-purpose A64) ISA coverage ledger
- [isa-coverage/a64-fpsimd.md](isa-coverage/a64-fpsimd.md) — AArch64 scalar FP, NEON, and extensions ISA coverage ledger
