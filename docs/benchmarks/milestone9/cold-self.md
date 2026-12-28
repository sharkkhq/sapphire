# Cold self-build: parsing, imports and layout

[Method, raw benchmark and profile](cold-profile.md) at `1597fa5c`. One `--no-cache --no-legacy-hydro-text` build of `src/sapphire.asm` took **478.498 ms** median. This is not a two-stage bootstrap. The profiled output matched `./sapphire` byte-for-byte.

## Parsing and symbols

The largest bucket was parsing and symbols (6,958 of 22,033 mapped samples). `core._symbol_slot` accounted for 1,015, or **4.61% of mapped samples**, not the entire bucket. `lexer._lex_core` had 867, `hlex.tokenize` 701, `lexer._intern_ident` 453 and `expr.eval` 365. `scan_common.streq` had 578 in a separate bucket; the flat profile cannot assign these comparisons to symbol lookup.

`src/core.asm` already has a word-at-a-time name hash with a page-boundary guard and a separate byte loop when `ST_OUT_BUF` is zero. `_symbol_slot` also serves hash-only requests. Before changing symbol representation, count hash-only versus lookup calls, name bytes scanned and probe lengths separately for local and global names. Preserve owner scope, collision checks and page-safe reads. Cycle samples are not invocation counts.

## Repeated imports

`blake3._blake3_g` (1,496) and `blake3.compress` (1,487) together accounted for almost all 3,021 hashing samples. The same [import paths as GLYF](cold-glyf.md) made 224 scalar one-shot calls and zero AVX2 calls.

| Caller | Calls | Input bytes | Calls at least 8 KiB | Bytes in those calls |
|---|---:|---:|---:|---:|
| `load_hydro_import` | 200 | 5,252,274 | 184 | 5,203,864 |
| `load_asm_import` | 24 | 431,582 | 22 | 427,012 |

Only 36 distinct contents (875,179 bytes) among 5,683,856 bytes processed. One occurred 16 times. Over 99% of bytes met the 8 KiB size threshold. Prioritize this shared cost before a self-build-only symbol rewrite. Even removing the entire hashing bucket would leave most work intact.

## Layout and output

`core_emit.assemble_file` had 1,470 exclusive samples and `x86_enc.encode_stmt` 945. Five layout iterations occurred in every trace, with median CPU intervals of 37.752, 10.203, 6.906, 6.580 and 5.702 ms. The last ends at scheduling. **Retries took 29.196 ms** median in aggregate, versus 0.497 ms for GLYF. Scheduling to write entry took another 21.885 ms.

`src/core_emit.asm` already caches eligible x86 encodings and tracks relaxable branches. Five iterations do not imply five complete re-encodings. Count bytes reused, expressions reevaluated and branches widened per pass before trying narrower invalidation. Preserve label positions, alignment, branch reachability and convergence; compare exact output across independent uncached builds.

`sys.mmap_anon` received 3,396 requests for 976,333,008 bytes, including backing for 438 Hydro requests (245,879,232 bytes before rounding). Peak child RSS was 372,120 KiB. Neither this difference nor the generic cache-miss count identifies an allocation leak or a specific locality problem.

## Parallel Hydro planning

With explicit `-j N` (`N > 1`), the direct frontend can distribute function bodies within a module before emitting statements. Each fork inherits the completed frontend and has private mutable IR, slot scratch, verification and register allocation state. The parent consumes only the allocation summary, slot homes and optional spill name. It still owns contract and symbol insertion, fragment reuse, diagnostics, statement emission and cost publication. A worker failure or unavailable lane leaves the original function for serial planning at its declaration. Target matrices do not nest pools.

`--cache-report` distinguishes `parallel_lowered_fns` (plans actually consumed, excluding cache hits and serial fallback) from `workers_used` (peak workers, including encoding). A nonzero worker count alone does not demonstrate parallel lowering. `SAPPHIRE_SCHED_REVERSE=1` reverses dispatch and bypasses the work threshold for differential testing, not timing.

The normal threshold is 4,096 units per module, one per body plus one per top-level statement in it. This is a scheduling heuristic, not a source limit. The self-build has many small modules: even the largest measured batch scored only 645. Launching a pool per small module cost substantially more than it saved. The normal self-build therefore still plans serially. After consuming worker plans the parent skips a second pool for final encoding, retaining spans for fragment publication.

## Worker reuse with explicit `-j`

A scheduling batch now forks at most one process per worker, not one per function or target. Each worker walks every Nth job in weighted dispatch order, returning one framed result per job. The parent drains one round at a time and publishes by source index. Failed matrix assemblies are replayed serially in target order for stderr. `workers_used` records the peak number of function workers launched in a batch, not a count of functions.

Local comparison against `a31224db`, with only the scheduler and caller changes applied to the same source snapshot. Linux x86-64, `build --no-cache --target sysv_x64`, wall ms including startup and output. Medians of five runs except the two large baseline builds (single observations). Each row produced identical bytes across all runs.

| Input | Previous -j4 | -j1 | -j2 | -j4 | -j8 |
|---|---:|---:|---:|---:|---:|
| 385 Hydro functions | 69.04 | 4.14 | 5.21 | 5.11 | 5.63 |
| GLYF | 120.91 | 56.06 | 58.13 | 59.80 | 56.11 |
| Compiler | 1202.11 | 357.32 | 374.03 | 380.37 | 379.24 |

The synthetic input extends the `tests/test_milestone5_cache.sh` pool fixture to 384 step functions plus main. Separate `qemu-x86_64 -strace` runs counted 385 `clone` calls before at `-j 4`, then 0, 2, 4 and 8 respectively. This removes per-function launch costs, **not** a speedup over serial builds: the parent still handles layout and copies every result through a pipe. These are local comparisons, not release qualification timings.
