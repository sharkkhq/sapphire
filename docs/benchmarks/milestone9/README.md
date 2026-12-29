# Sapphire 2.0 performance qualification

**Historical record.** Use these runs to compare the named revisions, not to predict current performance. From the repository root, run `ls docs/benchmarks/milestone9/*.json` to find the raw samples. For a new release candidate, follow [release qualification](../../qualification.md).

These are measurements, **not a release pass**. Each JSON file is named after the clean Git revision it measures. The compiler and harness SHA-256, Linux kernel, Ryzen 9 7950X, ABI (`sysv_x64`), profile (default), workers (auto), cache policy, sample times, CPU times for builds, RSS, image sizes and observed counters are in the files. RSS is `wait4` child high-water RSS in KiB; on Linux it can include pre-exec Python pages. Do not use small-process RSS differences as compiler-only memory deltas.

| Revision | Warm GLYF | Private edit | Multi edit | Warm diagnostics | Clean GLYF | Self-build |
|---|---:|---:|---:|---:|---:|---:|
| Advisory goal (ms, <) | 5 | 10 | 10 | 5 | 25 | 100 |
| [165f5c03](165f5c03.json) baseline | 12.018 | 2.510 | 3.062 | 0.044 | 167.282 | 1010.968 |
| [97647a71](97647a71.json) sparse live sets | 12.476 | 2.576 | 2.760 | 0.040 | 122.577 | 649.548 |
| [c7b325b9](c7b325b9.json) active register homes | 12.099 | 2.451 | 2.748 | 0.041 | 92.166 | 479.316 |
| [fb400a7c](fb400a7c.json) bitmap cleanup, cache reporting | 12.005 | 2.492 | 2.791 | 0.044 | 92.581 | 486.017 |
| [1fff16c1](1fff16c1.json) version and report default | 12.095 | 2.386 | 2.751 | 0.042 | 93.212 | 485.281 |
| [53af1491](53af1491.json) rejected hash optimization | 2.340 | 1.192 | 1.627 | 0.037 | 70.764 | 418.085 |
| [1e9b5fb9](1e9b5fb9.json) integrated candidate | 11.631 | 2.356 | 2.688 | 0.042 | 90.216 | 470.312 |
| [c014a34b](c014a34b.json) GLYF cleanup | 12.362 | 2.839 | 3.376 | 0.043 | 89.473 | 466.154 |
| [648050dc](648050dc.json) AVX2 cache hashing | 3.253 | 2.163 | 3.054 | 0.042 | 90.282 | 471.843 |
| [7c5db156](7c5db156.json) deferred import digests, names and layout | 3.438 | 2.180 | 3.082 | 0.041 | 69.945 | 420.692 |

[Cold profile follow-up](cold-profile.md#follow-up-at-7c5db156): the embedded semantic-only frontend no longer computes unused import digests. Both cold workloads improved, but remain above their advisory goals.

`648050dc` uses the existing BLAKE3 AVX2 implementation for cache inputs of at least 8 KiB on `sysv_x64` when the CPU and OS support it. Other inputs keep the scalar path. The warm GLYF median fell 74% from `c014a34b`; both clean builds remain above goal. The native bootstrap, QEMU AArch64 seed, previous compiler and solver-disabled rebuild produced the same Linux x86-64 compiler. The six-ABI corpus passed; full release qualification has not been repeated for this revision.

`c014a34b` and `1e9b5fb9` built byte-identical compilers. The GLYF input changed; do not attribute differences on unchanged workloads to compiler optimization. Against `165f5c03`, clean GLYF and self-build medians are down 46% and 54%, respectively.

The [integrated profile](1e9b5fb9-profile.json) and qualification used compiler SHA-256 `4f51dff5ce2c603f7f50636a41bb741d4d9f07d81a8226efa758707bbf9f7110`. `python3 tools/qualify.py --commit 1e9b5fb9 --output qualification.json -j 16 --suite-timeout 180` returned **not qualified**. All bootstrap comparisons, the independent rebuild and 54 corpus rows passed. `check` passed 336/416; `check-full` passed 356/467. Six suite runs exhausted the explicit 180-second budget. The pinned Unown checkout imports retired assembly companions in `unown/core/hash.hydro`. Milestone controls still failing include `test-hydro`, `test-glyf-cli`, `test-prove` and `test-difftest`. `make verify-release REVISION=1e9b5fb9 VERSION=v2.0.0 REQUIRE_EXECUTION=1` reproduced all six archives, but that does not override qualification failures. As of `ce5e28b9`, the publisher warns on missed timing targets and still requires complete, validated measurements.

The `53af1491` experiment is **not** a candidate. It met the warm target but failed the compiler's caller-clobber contracts (21 violations on `sysv_x64`, 22 on `aapcs64`). Standalone digest vectors did not detect this: Sapphire rejected the integrated contracts; VAPOR would need a caller-preservation oracle, and Defogger can compare actual registers but cannot establish a declared clobber budget by execution alone.

Medians of 30 runs. These are not the historical `30048567` workloads: canonical Hydro is lowered in-process, the compiler includes embedded Unown, and each CLI run writes a cache report. Every build includes startup and final image writing. Executables run outside the timed interval. The multi-module edit changes a non-inlined leaf's exit value and machine span, with image reuse disabled. The first three runs used the harness from `6fec117d`; their diagnostic responses describe the original proof and cannot establish a session hit. Starting at `fb400a7c`, `check` with `report_cache: true` adds `diagnostic_hit` after lookup. Timed requests must hit; the edited negative control must miss. The private edit stopped wrapping the immediate every 200 runs (no change for 30 runs).

From a clean checkout of the revision, run `make`, then `python3 tools/bench_milestone5.py --runs 30 --json > BENCHMARKS.json`. For revisions predating the harness, use its pinned implementation with the candidate directory as `ROOT` (from the harness checkout):

```bash
PYTHONPATH=tools python3 -c 'import os,bench_milestone5 as b; b.ROOT=os.environ["CANDIDATE"]; b.main()' --runs 30 --json
```

Set `CANDIDATE` to the absolute path of a clean, built worktree. The current harness requires the new server field; use `6fec117d` for older compilers.

## Cold-build profiles

[Cold profile at `1597fa5c`](cold-profile.md) separates wall time, hardware counters and compiler phases. The [frontend reuse comparison](cold-profile.md#frontend-reuse-at-f4792e08) measures the later reduction in repeated parsing and its peak-memory cost. [GLYF](cold-glyf.md) and [self-build](cold-self.md) break down repeated import hashing and layout passes.

Run `python3 tools/profile_release.py` from a clean built checkout on Linux with `perf` user-cycle access. The [baseline](165f5c03-profile.json) and [post-allocation](1fff16c1-profile.json) profiles use one sample per 100,003 user cycles, attributed to the nearest preceding symbol in a byte-identical self-build. These are exclusive samples, not additive wall times. Source-loading helpers include import work; kernel I/O, scheduler waits and page faults are not measured by this event. A missing bucket means no samples, not no work.

Register allocation fell from 4,421/7,722 to 429/3,598 mapped samples for GLYF, and from 29,653/49,123 to 2,337/21,573 for the compiler. The change enumerates set bits and retires homes only after every remaining interval starts strictly past their endpoint. It preserves value order, point conflicts and FP/vector aliasing. Parsing and symbol handling remained at 1,025 and 6,956 samples respectively; neither cold target was met.

## Qualification follow-up

`7534408a` repaired `tests/test_glyf_cli.sh`: the six-ABI checks now use canonical modules, and the native and QEMU round trips build the same `tools/glyf/main.asm` as the benchmark. Explicit name ordinals avoid redundant `..0` fills in `std/font/glyf3_icon.hydro`. This focused pass does not change the recorded qualification verdict.

Compiler follow-up for Milestone 10: `src/compiler/ir/direct_stmt.asm` (`_record`) saves `abi.ret0` for zero-fill even after a void call. Sapphire caught this undefined read on all six ABIs. VAPOR should generate void calls followed by partial record literals with live and dead return-register homes. Defogger can trace the spill and restore, but needs the callee contract to identify the undefined value. Preserve live homes and stack budgets when fixing the lowering; an experimental function-wide reservation changed the bootstrap image and was not retained.
