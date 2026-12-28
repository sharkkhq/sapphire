# Cold GLYF: import work dominates

[Method, raw benchmark and profile](cold-profile.md) at `1597fa5c`. `tools/glyf/main.asm` with `--prune --no-cache` took **89.845 ms** median. The image SHA-256 was `4a21a35994ff42a17d93a955e7f1b5cd4bc0967291c8678a618c302a3fb6d86f`. The harness checked exit 1 and the GLYF usage message, not rendering performance.

## Import hashing

`blake3._blake3_g` and `blake3.compress` accounted for 692 and 422 of 3,724 mapped user-cycle samples. The entire hashing bucket was 1,132 samples. A separate entry trace found **115 scalar and zero AVX2 one-shot calls**:

| Caller in `tools/hydro/interop.asm` | Calls | Input bytes | Calls at least 8 KiB | Bytes in those calls |
|---|---:|---:|---:|---:|
| `load_hydro_import` | 107 | 1,976,341 | 71 | 1,815,544 |
| `load_asm_import` | 8 | 161,526 | 8 | 161,526 |

Only 31 distinct contents (692,502 bytes) among 2,137,867 bytes processed; the most repeated occurred ten times. This is not a count of distinct paths. About 92% of input bytes were large enough for the threshold used by `src/host/cache.asm` on supported CPUs. The import calls go directly to `blake3.hash`, not through that dispatcher.

**First experiment:** test the existing CPU-gated large-input implementation at import sites, retaining the scalar fallback and checking transitive vector clobbers. Separately test digest reuse within a build for the same immutable source snapshot. Do not key on path or length alone, merge module identities, or skip dependency tracking. Rehashing to discover duplicate content would defeat the purpose. The two experiments target overlapping costs; their potential gains cannot be added.

## Other costs

`hlex.tokenize` led non-hash symbols (246 samples), followed by `ir_regalloc.allocate_func` (129) and `x86_enc.encode_stmt` (128). `core._symbol_slot` was outside the top 20. Measure repeated tokenization by source snapshot before redesigning the symbol table.

All five traces showed three layout iterations. Median intervals were 2.299, 0.298 and 0.202 ms; **all retries together cost 0.497 ms** median. Avoiding them cannot close the 64.845 ms wall-time gap. The first interval through entry to portable validation alone took 81.904 ms of traced CPU time.

`sys.mmap_anon` received 1,378 requests for 252,855,704 bytes, including the backing for 186 Hydro requests (86,851,456 bytes before rounding). Compare with 62,896 KiB peak child RSS. Measure touched pages and allocation lifetimes before shrinking arenas; requested capacity is not resident memory.
