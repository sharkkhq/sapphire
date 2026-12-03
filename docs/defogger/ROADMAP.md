# Defogger — master plan

**Guiding principle:** no observable machine behavior beyond inspection.
**Invariant:** never cover anything up. Unknown, unobserved, inferred and measured data are separate and labeled. No silent mutation of the target. Investigate root causes fully, fix them cleanly, then keep improving.

Design reference: [`architecture.md`](architecture.md). Evidence: [`research/`](research/)
(`kyogre-internals.md`, `cpu-debug.md`, `gpu-hw-tracing.md`).

## Measured host facts that drive the plan

| Fact | Source | Consequence |
|---|---|---|
| Kyogre emits native x86-64 ELF executables (`std/abi/elf64.asm` W^X header) and builds natively for the host (`HOST_ABI=sysv_x64` on x86-64, `aapcs64` on AArch64) | internals §4.1 | Defogger is a native x86-64 freestanding binary, built directly by the native self-hosted `./kyogre` assembler |
| The assembler's x86/A64 disassemblers are coupled to assembler state | internals §3.1 | Standalone native structured decoders live in `tools/defogger/arch/{x86,a64,gpu}/` |
| ptrace, single-step and AVX-512 xstate work as an unprivileged user | cpu §1.3 | M0 is feasible without root |
| The retired-conditional-branch counter is exact. SpecLockMap probes returned 0 | cpu §8.3 | rr-style native replay is feasible on this Zen 4 |
| Zen 4 has LbrExtV2 (depth 16), IBS, and AMD DR address-mask range watchpoints | cpu §7.1, §3.3 | Low-overhead branch history, sampling and range watchpoints |
| GPUs: Navi 22 `gfx1032` and Raphael `gfx1036` (RDNA2) | gpu §1 | Offline PM4 decoding first. Live GPU work needs exclusive-machine gating |
| Privileged x86 (`MOV CR/DR`, `LGDT`/`LIDT`, `RDMSR`/`WRMSR`, `IN`/`OUT`, `XSAVE`, AVX-512) and A64 debug system-register encodings were initially absent | internals §6.1 | Added to the assembler with oracle tests in Wave 1 before building bare-metal stubs |

## Layout and build

- Code: `tools/defogger/` (see `tools/defogger/README.md` for module layout). Tests: `tests/defogger/`. Docs: `docs/defogger/`.
- Build file: `tools/defogger/build.mk` is included by the root `Makefile`. Run `make defogger`, `make advise-defogger`, `make test-defogger` (or `make -f tools/defogger/build.mk <target>`), and `make check-full`.
- `KYOGRE ?= ./kyogre` selects the assembler binary (override when testing against a specific build).
- Default tests never touch `/dev/dri`, GPU debugfs or the display (live GPU tests are opt-in via `DEFOGGER_GPU_LIVE=1` with `flock` + fail-closed guards). QEMU tests run headless (`-display none -net none`, TCG, bounded timeouts).

## Milestones

| M | Increment | Status |
|---|---|---|
| **M0** | Native x86-64 CLI: launch/attach, stop/continue, software and hardware breakpoints, `si`, GP and xstate registers, memory and maps, native x86 decode, listing-backed provenance, effect ledger, `caps` | done (wave 1) |
| **M1** | Threads/exec/signals state machine, watchpoints (including AMD range masks), TUI, RSP client (QEMU x86/A64), `.defogger` sidecar import, register/ABI descriptors, A64 decode | done (wave 2) |
| **M2** | KTR trace store: chunks, codecs, indexes, LOD timeline, `seek/find/lastwrite` | done (waves 1–2) |
| **M3** | Reverse reference: single-step audit recorder, snapshots, QEMU TCG plugin + record/replay | done (wave 3) |
| **M4** | Bare-metal KDP stubs for x86-64 (16/32/64 bring-up) and AArch64 QEMU virt; UART/COBS; RSP gateway | done (waves 2–4) |
| **M5** | Runtime contract checking, Kscript VM, differential (x86 vs A64, RDNA2 vs RDNA3) | done (waves 3–4) |
| **M6** | KHD hardware descriptions (RDNA2/3, a7xx); CPU/GPU correlation; rr-style native replay pilot (retired conditional branches) | done (waves 1, 3–5) |
| **M7** | Wayland GUI, GPU provenance, SQTT/SPM/counter import, RGP `.rgp` export, IBS/LBR perf views, live GPU wave debugging | done (waves 4–7) |
| **M8** | ETM/ETE/PT imports, broader replay, more OS/probe backends, performance & hardening | ongoing |

## Wave 1 (complete, merged into historical `kdb` branch)

All six lanes merged and verified: `make -f tools/defogger/build.mk test-defogger` (ptrace, KTR, KHD, provenance, x86dec), plus `tests/test_privisa.sh` and the self-host fixed point. Historical lane branch names used `kdb-<lane>` (git cannot create `kdb/<lane>` while a `kdb` branch exists). `test-defogger` requires an assembler with `--defogger` support (`make kyogre`).

### Wave 1 lanes

| Lane | Branch | Owns | Delivers |
|---|---|---|---|
| A ptrace | `kdb/ptrace` | `tools/defogger/{main.asm,build.mk,core,target/linux,platform/linux}`, `tests/defogger/test_ptrace.sh`, fixtures | M0 CLI vertical slice |
| B x86 decode | `kdb/x86dec` | `tools/defogger/arch/x86/`, `tests/defogger/test_x86dec.sh` | Native structured x86 16/32/64 decoder and formatter, checked against an objdump oracle |
| C provenance | `kdb/provenance` | `src/` debug-info hook (`--defogger`), `tools/defogger/provenance/`, `tests/defogger/test_provenance.sh` | Versioned `.defogger` sidecar plus reader. Self-host fixed point preserved |
| D privileged ISA | `kdb/privisa` | `src/x86_enc.asm`, `src/x86_dis.asm`, `src/a64_enc.asm`, `src/a64_dis.asm`, oracle tests | Encodings needed for bare-metal stubs |
| E KHD + PM4 | `kdb/khd` | `tools/defogger/{desc,decode,descriptions}/`, `tests/defogger/test_khd.sh` | Declarative register/packet descriptions and offline PM4 type-3/4/7 decoder |
| F trace store | `kdb/ktr` | `tools/defogger/trace/`, `tests/defogger/test_ktr.sh` | KTR v1 writer/reader, chunk index, crash-tail recovery, synthetic benchmark |

Integration: each lane merges into `kdb`, and its worktree and branch are then deleted. `kdb` merges to `main` only with the owner's approval.

## Wave 2 (complete, merged into `kdb`)

All seven lanes merged. `test-defogger` runs 10 suites (ptrace, cli, ktr, khd, provenance, x86dec, a64dec, rsp, bare, kscript). Notable results: x86 decoding matches objdump on 1.63M instructions with zero deltas; A64 decoding matches llvm-objdump exactly on real code; KTR `seek_time` takes 1–2 µs; the KDP stubs are 6.9 KiB (x86-64) and 11 KiB (A64); Kscript evaluates 158M native predicates/s.

### Wave 2 lanes

| Lane | Branch | Owns | Delivers |
|---|---|---|---|
| A cli-m1 | `kdb-cli` | `main.asm`, `core/`, `target/linux/`, `platform/linux/`, `api/` (except `event.asm`) | `.defogger` and decoder wiring (`disas`/`ni`/`finish`/`where`/`contract`), threads/clone/exec state machine, watchpoints including AMD range masks, workaround removal |
| B1 x86exact | `kdb-x86exact` | `arch/x86/` | Exact text parity with objdump; EVEX disp8\*N, FP16/AMX, 3DNow |
| B2 a64dec | `kdb-a64dec` | `arch/a64/` | Native structured AArch64 decoder checked against an llvm-objdump oracle |
| C rsp | `kdb-rsp` | `target/rsp/` | GDB RSP client plus target XML; headless QEMU x86-64/AArch64 tests |
| D stubs | `kdb-stubs` | `stub/`, `target/kdp/` | KDP v1 framing; bare-metal x86-64 (real→long mode) and AArch64 virt stubs; host KDP client |
| E polish | `kdb-polish` | `trace/`, `desc/`, `decode/`, `descriptions/`, `gpu-specgen` | Low-microsecond KTR seek, native `crc32`, `advise` proofs, KHD field enums, workaround removal |
| F kscript | `kdb-kscript` | `script/` | Bounded, deterministic Kscript compiler, verifier and VM |

## Wave 3 (complete, merged into `kdb`)

Wave 3 added two extra lanes: J moved import aliases to file scope, and K added the strict `advise` gate. `test-defogger` starts with `tests/defogger/test_advise_gate.sh`: `kyogre advise --strict --contracts` over all 22 entry points, with no allowlist. Other results: exact instruction-level recording with reverse debugging; QEMU TCG plugin and icount record/replay; rr-style native replay at about 1.2× native; PMC/IBS/LBR source attribution; a TUI that navigates 1e8 events in under 54 µs; runtime contracts plus x86↔A64 and RDNA2↔RDNA3 differential debugging; SMP bare-metal stubs with full vector state; zero-residual A64 decoding; µs-level `last_write`/`find_next`.

**Lesson:** lanes that pass in isolation can break each other at merge time (stack budgets, format changes). Every merge must run the full gated `test-defogger`, and widening a contract is never an acceptable fix.

### Wave 3 lanes

| Lane | Branch | Owns | Delivers |
|---|---|---|---|
| A integrate | `kdb-integrate` | `main.asm`, `core/`, `target/linux/`, `target/common/` | Common target interface for ptrace, RSP and KDP (`target remote`/`target kdp`); Kscript conditions, assertions and `source`; exact `rwatch` via the decoder; range watchpoints on new threads; command registration table |
| B record | `kdb-record` | `capture/audit*`, `replay/{controller,verify,qemu}*`, `adapters/qemu/` | M3 single-step audit recorder → KTR, register/page snapshots, exact reverse queries, QEMU TCG plugin and icount record/replay |
| C rr | `kdb-rr` | `replay/native*` | rr-style native replay on Zen 4 (retired-conditional-branch counter, recorded syscalls and signals) for a whitelisted envelope |
| D perf | `kdb-perf` | `capture/perf*`, `export/` | PMU counters, IBS, LbrExtV2, sampling → KTR; Perfetto export; latency/stall attribution |
| E tui | `kdb-tui` | `ui/` | Terminal UI: source+disasm, regs, memory, packets, timeline (LOD), counters, contracts; <16 ms navigation |
| F analysis | `kdb-analysis` | `contract/`, `diff/` | Full runtime contracts (stack_max watermark, vector/flag clobbers); x86↔A64 and RDNA2↔RDNA3 differential alignment |
| G exact | `kdb-exact` | `arch/` | Zero residual A64 diffs, full SVE/SVE2/SME, x86 APX/AVX10.2, wider feature masks |
| H proofs | `kdb-proofs` | `trace/`, `script/`, `src/advise*` | µs-level `last_write`/`find_next`, pager for every query, advise proofs of vtable population, all Kscript routines proven |
| I stubs | `kdb-stubs2` | `stub/`, `target/kdp/` | SMP rendezvous, full vector state (A64 Q0–31, x86 XSAVE), all comparators, interrupt-driven halt, KSP1 predicates in-stub, 16/32-bit targets |

## Wave 4 (complete, merged into `kdb`)

One `defogger` binary (421 KiB) carries every command: record, reverse, rr, perf, contract, diff, tui and target. The live TUI and a pure-asm CPU-rendered Wayland GUI share one view model; GUI tests run only in the offscreen sandbox. Decoders: RDNA2/3, ir3 and SPIR-V; x86 and AArch64 at zero residuals (including SVE2 and SME2). The stubs carry full SVE/SME state at any vector length, with KDP bulk transfer. Native replay handles multi-threaded programs and verifies xstate. The streaming recorder costs 12 B/insn. Differential debugging slices back to the root cause. Kscript compiles in an arena (stack 21.6 KiB → 320 B). `--path-prefix-map` plus hash-verified source lookup makes sidecars reproducible. Gate: 24 entries, 20 suites.

### Original wave 4 backlog

- GPU ISA decoders: RDNA2/3 against the LLVM oracle, Adreno ir3, SPIR-V. GPU shader per-op provenance (in `src/shader.asm`; wait until the graphics work settles).
- CPU↔GPU timeline: capture DRM submit/fence ioctls (ptrace), decode PM4 in the timeline, and calibrate clock domains. Live GPU counters, SQTT and wave debugging only with exclusive-machine gating.
- Wayland GUI (CPU-rendered, through `std/os/wayland`), tested invisibly with the offscreen skill.
- Replay envelope: multi-thread, vDSO, xstate verification, CPUID faulting after exec. Audit recorder streaming and scale. Multi-thread perf capture.
- Remaining decoder tail: SVE gather/scatter, SME2, XOP/FMA4. Full SVE/SME state and variable vector lengths in the stubs.
- Kscript compiler: move its 21.6 KiB stack frame into an arena. Dataflow slicing for divergence root causes. One `defogger` binary that registers every command table.

## Wave 5 (complete, merged)

- **Live GPU:** amdgpu submit capture via ptrace (IBs and BOs, falling back to PEEKDATA for PFNMAP mappings), fence polling, and CPU↔GPU calibration at ±1.9 µs. KFD 1.23 attach, snapshots and queue creation work unprivileged on both GPUs. The doorbell does not yet execute, so wave control is unverified.
- **Kernel hazard:** SIGKILL of the debugger while it holds DBG_TRAP wedges amdkfd on 7.2.15. Live KFD tests are now opt-in, never kill, and clean up on signals; `docs/defogger/gpu-waves.md` §5 has a ready-to-file bug report.
- **GPU provenance:** per-instruction tables for RDNA2/3, ir3 and SPIR-V. All 100,301 aquarium instructions are mapped; output bytes are unchanged.
- **Decoders:** RDNA residuals are down to about 0.0015% on 1M random words; ir3 matches Mesa `ir3-disasm` exactly.
- **rr:** process trees, intra-tree IPC and MAP_SHARED, rseq, io_uring.
- **Live AArch64 contracts:** SIMD, SVE, FPCR/FPSR and CPU tier.
- **UI:** path elision, pure-asm TrueType, UTF-8 and wide characters, an XKB compiler, fractional scale. Goldens no longer depend on the host.

### Original wave 5 backlog

- **Needs owner approval:**
  - Live GPU capture: DRM submit/fence ptrace capture, CPU↔GPU timeline, counters, SQTT, wave debugging. These need exclusive GPU access.
  - Report the QEMU 11.1.2 real-mode DR0 crash upstream.
  - Install `meson`, `ninja` and `mako` to build Mesa `ir3-disasm` as an ir3 oracle.
  - Merge `defogger` into `main`.
- RDNA random-sweep residuals: about 1% false positives and 0.1% false negatives (DS `data1`, VOP3 `op_sel` legality, MIMG g16).
- GUI: Unicode glyphs, full XKB layouts, fractional scale. TUI/GUI: elide long paths from the left.
- rr: fork/vfork/clone3/io_uring. Live AArch64 SIMD contracts and CPU-tier checks over RSP.
- GPU shader per-op provenance in `src/shader.asm`, once the graphics work settles.

## Wave 6–7 (complete, merged): full GPU integration

- **KFD:** root causes found: the VM root clear race (fixed by `close(dup(drm_fd))` before ACQUIRE_VM) and a missing EXECUTABLE flag. PM4 and AQL queues run on both GPUs.
- **Live waves:** suspend, CWSR registers, disassembly, source and resume, on gfx1036 and gfx1032. gfx1032 is allowed only with ptrace-observed ACQUIRE_VM on every node, because the kernel oopses otherwise.
- **The GPU is a first-class target:** waves appear in `info threads`, shaders are associated by content hash, and the CPU+GPU timeline is unified.
- **Shader debugging:** a pure-asm RDNA2 trap handler (344 B) provides breakpoints, single-step, watchpoints and exception stops.
- **GPU performance:** counters, SQTT and SPM, attributed to source, with Perfetto export. Overhead is ≤1.2% for SQTT plus SPM.
- **GPU replay:** bit-exact replay, `goto submit`, single-dispatch extraction, and cross-GPU differential replay.
- **Graphics inspection:** a per-draw state tracker and an RDNA2 swizzled surface viewer.
- **Capture decoders:** msm and dxg, plus exact RDNA text on 1M-word sweeps. Offline A64 SIMD/SVE traces.
- **Kernel bugs** documented in docs/defogger/gpu-waves.md and ready to file: the SIGKILL deadlock, the gfx1032 suspend_queues NULL dereference, and the VM root clear race.

## Wave 6 backlog (original)

- **Host:** reboot to clear the wedged KFD D-state processes. Then root-cause the doorbell rptr=0 problem, verify live wave suspend and CWSR reads, and re-run the live gpucap and KFD tests.
- **Needs owner approval:** GPU counters and SQTT (exclusive profiling lease; may affect clocks and power). Filing the amdkfd bug upstream.
- RDNA random text residuals (MIMG NSA lists, rare encodings). Offline AArch64 SIMD/SVE state in traces. msm and dxg capture hooks.

## Post-Wave 7 (merged to `main` & hardening)

- **Rebrand & root integration:** moved from `kdb` to `defogger` (`tools/defogger/`, `tests/defogger/`, `docs/defogger/`), integrated into the root `Makefile` (`make defogger`, `make advise-defogger`, `make test-defogger`, `make check-full`).
- **Verification gate:** **37** strict `advise` entry points (`tests/defogger/test_advise_gate.sh`) and **29** Defogger test suites (`tools/run_suites.py --tier defogger`).
- **RGP `.rgp` export:** pure-assembly SQTT v1.6 `.rgp` exporter implemented in `tools/defogger/capture/gpuperf/rgp_writer.asm`.
- **Performance & code quality:**
  - Hash-indexed string interning (`str_intern_ht`, FNV-1a open-addressed table) in `src/debug_info.asm` (`write_defogger_file`), cutting `--defogger` assembly time on `src/kyogre.asm` by 4.2× with byte-identical output.
  - 8-byte LZ4 compression/decompression loops (`tools/defogger/trace/lz4.asm`) and deduplicated zero-stack `kidx_sift_down` (`tools/defogger/trace/index.asm`).
  - Cached SSE4.2 `crc32c_has_hw` detection in `crc.bss` (`tools/defogger/trace/crc.asm`) and 64 KiB buffered Perfetto/Chrome JSON export (`tools/defogger/capture/perf_driver.asm`).
  - Division-free 1× raster fast paths and linear `gpuimg` decode (`tools/defogger/ui/`), bulk `process_vm_writev` stack poison with fallback (`tools/defogger/contract/`), and monotonicity-guarded slice cursor / hoisted `gpu_buf_diff` (`tools/defogger/diff/`).

## Remaining backlog

- Faster A64 SIMD trace capture (bulk register reads instead of one RSP `p` packet per register).
- Wave debugging on graphics queues (needs root or kernel support).
- File the amdkfd bugs upstream (needs owner approval).
