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
