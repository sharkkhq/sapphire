# Lexer & TOML Fast Paths (#277 item 4)

This change adds portable, word-parallel (SWAR) fast paths and table lookups to:

- `src/lexer.asm` (Sapphire lexer)
- `src/toml.asm` (Sapphire manifest/parser)
- `tools/hydro/lexer.asm` (Hydro lexer)

No new dependencies, no bootstrap/version changes, and no changes outside these files, targeted tests, and this document.

## What changed

### `src/lexer.asm`
- **Identifier probe:** the first 8 continuation bytes are checked with an unrolled
  256-byte character-class LUT probe; short identifiers avoid the per-character
  loop-control overhead and long identifiers fall through to the existing scalar
  LUT loop. This is the main measured win on real assembly sources.
- **Long strings:** `_lex_scan_str_swar` scans 8 bytes at a time for `"`, `\`, or
  any control byte `< 0x20`, using exact first-hit `ctz64` selection. It is only
  called when at least 32 bytes remain; shorter strings keep the scalar path.
  A control byte other than LF/CR falls through to scalar handling, preserving
  the original permissive string rules for non-LF/CR control bytes.
- **Block comments:** 8-byte SWAR scan for `*` or LF, preserving line counting
  and exact `*/` termination. Remaining `< 8` bytes use the scalar tail.
- **Line comments:** kept the existing 8-byte SWAR scan (a 16-byte variant was
  benchmarked and was not consistently faster on the corpus, so it was not kept).

### `tools/hydro/lexer.asm`
- Same unrolled 8-byte character-class identifier probe.
- `_hydro_scan_str_swar` with a 32-byte call threshold for long strings.
- 8-byte SWAR block-comment scan for `*`/LF with line/column tracking.
- 8-byte SWAR raw-payload `[=[...]=]` scan for `]`/LF, preserving payload
  bounds and line/column updates.
- Existing line-comment SWAR retained.

### `src/toml.asm`
- Added a 256-byte bare-key LUT (`_toml_key_lut`, bit 0 = key start,
  bit 1 = key char). Inline loops in `parse_section_line`, `parse_kv_line`, and
  `parse_v2_kv` avoid per-character helper calls; public `is_key_start` /
  `is_key_char` use the same LUT and reject values above 255 as before.
- `parse_toml` scans lines with an 8-byte SWAR `\n` loop and scalar tail.
- `_toml_scan_str_swar` scans quoted values/array strings for `"` or control
  bytes `< 0x20`, called when at least 16 bytes remain; short values stay scalar.
- `parse_str_or_array_val` copies the safe prefix found by the SWAR scan in
  8-byte words, then handles the stop byte/tail scalar.

## Safety and contract model
- All fast paths use general-purpose registers only (SWAR); no FP/SIMD vector
  registers are touched. Existing `abi.volatile_gp`/role contracts do not need
  vector-clobber propagation to callers.
- Every 8-byte load is statically gated by a remaining-length check
  (`remaining >= 8`, `pos <= end - 8`, etc.); all tails are byte-scalar and
  never read past `[src, src + len)`.
- The new helper contracts declare exactly `abi.arg0..abi.arg5`, `abi.t0`,
  `abi.t1`, and `flags`; `parse_quoted_val` gained a small frame (`stack_max`
  128) for the helper call. Full `src/sapphire.asm` and `tools/hydro/hydro.asm`
  contracts are clean on `sysv_x64`, `aapcs64`, and `darwin_a64`.

## Measurements

Measured on this x86-64 host with interleaved old/new runs of the same freestanding
harness (old = sources before this change, new = sources after). Medians in ms:

| Module / corpus | Old | New | Speedup |
| :--- | ---: | ---: | ---: |
| `src/lexer` — 12 KB real `src/toml.asm` slice, 400 iters | 6.76 | 6.01 | **1.125× (+12.5%)** |
| `src/lexer` — 16 KB string/comment-heavy `src/advise.asm` slice, 400 iters | 9.64 | 8.87 | **1.087× (+8.7%)** |
| `tools/hydro/lexer` — 16 KB `std/storage/sidx.hydro`, 800 iters | 18.87 | 17.49 | **1.079× (+7.9%)** |
| `tools/hydro/lexer` — 16 KB `std/bifrost/shaders.hydro`, 800 iters | 151.50 | 134.74 | **1.124× (+12.4%)** |
| `src/toml` — 9 KB realistic rich manifest, 500 parses | 10.82 | 8.50 | **1.272× (+27.2%)** |

Harness measure includes the same loop/allocation stubs for old and new; absolute
times are not comparable across machines.

## Verification
- `tests/difftest/specs/lexer_fastpath.spec`: 36 long-token/comment/string vectors,
  guard-page-backed buffers, compared against the frozen AArch64 scalar reference
  and cross-architecture portable runs (`sysv_x64` native + `aapcs64` qemu).
- `tests/test_lexer_toml_fastpath.sh`: runs the differential spec, Hydro golden
  token dump (`tests/fixtures/hydro_lexer_fastpath.hydro` / `.expected`), Hydro
  compile check, rich `sapphire.toml` build, and TOML long-string/control/trailing
  diagnostics.
- `tests/test_selfhost.sh`: sysv_x64 and aapcs64 Stage-0 → Stage-1 → Stage-2
  fixed points and cross-host byte identity pass.
- Full targeted difftest run: 371/371 spec vectors pass; `tests/hydro/run.sh`,
  `tests/test_check_config.sh`, `tests/test_resolve.sh` pass.
- Full contract verification: `src/sapphire.asm` `1794 proven, 0 violated,
  0 unproven, 0 findings` on `sysv_x64`, `aapcs64`, `darwin_a64`;
  `tools/hydro/hydro.asm` clean on `sysv_x64` (479), `aapcs64` (469), and
  `darwin_a64` (469).

## Limitations / future work
- Identifier scanning beyond the unrolled first 8 continuation bytes remains
  scalar LUT-based. Full 8-byte SWAR identifier classification was not kept
  because it needs several 64-bit constants live and did not beat the unrolled
  probe on the predominantly short-identifier corpus.
- SIMD/vector-register fast paths (SSE2/NEON/AVX2) were intentionally not used:
  existing caller contracts only declare `abi.volatile_gp`, so touching vector
  state would require widening contracts across compiler callers outside this
  item's file scope.
- TOML line/key/string scanning keeps the existing single-line, no-escape dialect
  semantics; only the hot byte-scanning loops were optimized.
- The `src/toml.asm` string helper threshold (16 bytes) and lexer thresholds
  (32 bytes) were chosen from measurements; very short strings/comments remain
  scalar to avoid helper-call overhead.
