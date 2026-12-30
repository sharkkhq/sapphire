# Unicode standard library

Sapphire's Unicode APIs are split by dependency cost. Import the narrowest module
that does the job; importing a module emits 0 bytes, and assembly callers explicitly
emit the regions they use. Hydro callers import the canonical `.hydro` directly.

## Tier 1: zero-table, freestanding UTF codec

`std/unicode/utf.hydro` is Layer 1, freestanding, and proven across all six ABIs:
`sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
It emits **0 bytes on import** and has **0 `rodata`**: no Unicode tables, OS imports,
syscalls, or hidden allocation. Use it for parsers, protocol codecs, and other
code that should not pull in Unicode property tables.

| Surface | API and behavior |
| --- | --- |
| Scalars and boundaries | `is_scalar`, `is_surrogate`, `is_high_surrogate`, `is_low_surrogate`, `decode_surrogate_pair`, `encode_surrogate_pair`, `utf8_encoded_len`, `utf16_encoded_len`, `is_utf8_boundary` |
| Streaming UTF-8 | `Utf8State`, `utf8_init`, `utf8_feed`, `utf8_feed_resync`, `utf8_flush`; `-1` means incomplete, and `0xFFFD` is replacement. Resynchronization reports whether the byte was consumed so callers can retry it. |
| Slice UTF-8 | `utf8_decode`, `utf8_decode_lossy`, `utf8_decode_prev`, `utf8_encode`, `utf8_count`, `validate_utf8`; `utf8_encode_bounded` is available for bounded output. Lossy decoding uses WHATWG maximal subparts: an invalid prefix consumes only the valid prefix, not the following ASCII or invalid lead byte. |
| UTF-8 validation acceleration | `validate_utf8` includes a SWAR ASCII fast path; opt-in `validate_utf8_simd` and x86-64 `validate_utf8_avx2` use separate regions. The scalar API is GP-only. |
| BOM checks | `utf8_has_bom`, `utf16le_has_bom`, `utf16be_has_bom` inspect bytes without stripping them. |
| UTF-16LE/BE | `utf16le_decode`, `utf16be_decode`, `utf16le_decode_lossy`, `utf16be_decode_lossy`, `utf16le_encode`, `utf16be_encode`, `utf16le_validate`, `utf16be_validate`; strict and lossy slice transcoders are listed below. |
| UTF-16/UTF-8 slices | `utf16le_to_utf8_strict`, `utf16be_to_utf8_strict`, `utf16le_to_utf8_lossy`, `utf16be_to_utf8_lossy`, `utf8_to_utf16le_strict`, `utf8_to_utf16be_strict`, `utf8_to_utf16le_lossy`, `utf8_to_utf16be_lossy`. They return `(written, success)`; truncation returns `(written, false)`, and empty input returns `(0, true)`. BOMs are not silently stripped. |
| Win32 UTF-16LE strings | `utf8_to_utf16le_z`, `utf8_to_utf16le_z_lossy`: capacity is in UTF-16 units, including the terminator; NUL is written on success, truncation, or error when capacity permits. Zero units fails; one unit with empty input succeeds and writes NUL. |
| UTF-32 bridge | `utf8_to_utf32`, `utf8_to_utf32_lossy`, `utf32_to_utf8`, `utf32_to_utf8_lossy`, `utf16le_to_utf32`, `utf16be_to_utf32`, `utf32_to_utf16le`, `utf32_to_utf16be`. Use caller-owned UTF-32 codepoint arrays to bridge to `std/unicode/norm.hydro`. Strict APIs reject invalid scalars (`0xD800`, `0x110000`); lossy APIs replace them with `U+FFFD`. |

`std/unicode/grapheme.hydro` is also Layer 1, zero-table, and freestanding. It
imports `utf.hydro` and exposes `GraphemeIter`, `grapheme_init`, `grapheme_next`,
`grapheme_count`, and `is_grapheme_extend`. The iterator returns `(byte_offset,
byte_len)` and advances past each lossy UTF-8 subpart; `(0, 0)` marks exhaustion
or a nil iterator/source. The caller owns the iterator and source storage. Emit
`text` to include the iterator and its UTF-8 dependency.

The scaffold implements CR/LF and controls, Hangul composition, the common Extend
ranges and ZWJ, Extended_Pictographic/Extend*/ZWJ sequences, and paired Regional
Indicators. The pictographic and extend ranges are deliberately limited; this is
not full Unicode grapheme property coverage or Indic conjunct segmentation.

## Tier 2: table-backed properties, normalization, casing, and display

| Module | Public surface |
| --- | --- |
| `std/unicode.hydro` | Facade re-exporting all of `utf.hydro`, plus `display_width`, General Category (`unicode_general_category`, `GC_*`), identifier/whitespace predicates (`unicode_is_id_start`, `unicode_is_id_continue`, `unicode_is_whitespace`), and Emoji (`unicode_is_emoji`). Emit `text`/`rodata` for display width and `text_props`/`rodata_props` for properties; `text_simd` and x86-64 `text_avx2` are opt-in. |
| `std/unicode/case.hydro` | `to_lower`, `to_upper`, `is_cased`, `is_case_ignorable`, and `table` for simple per-codepoint casing. Not full multi-codepoint case folding. |
| `std/unicode/norm.hydro` | UAX #15 normalization: `ccc`, `compose`, `decompose_canon`, `decompose_compat`, `normalize_nfd`, `normalize_nfc`, `normalize_nfkd`, `normalize_nfkc`; `table` exposes the underlying tables. Normalization functions take UTF-32 scalar slices and caller-owned output storage. |
| `std/unicode/props.hydro` | `lookup`, `lookup_strings`, `basic_emoji_ranges`, `contains` for Unicode property escapes and range data. The property table is opt-in through `text`/`rodata`. |

The table-backed modules are Layer 1 but not zero-table. They use static read-only
Unicode data and no OS services. In assembly, emit the selected module's `text` and
`rodata` as appropriate; for SIMD, explicitly emit the optional region as well.

## Tier 3: scaffolded and lower-ROI roadmap

Extend `std/unicode/grapheme.hydro` with the full Emoji/Indic tables as TUI,
editor, and Bifrost requirements warrant.

Planned on-demand modules target Layer-1, caller-owned-storage APIs (not yet
implemented):

| Module | Planned API |
| --- | --- |
| `std/unicode/fold.hydro` (or extension to `case.hydro`) | `case_fold_utf8`, `case_fold_eq_utf8`: full multi-codepoint case folding |
| `std/unicode/bidi.hydro` | `bidi_levels`: UAX #9 Bidirectional Algorithm |
| `std/unicode/linebreak.hydro` | `linebreak_next`: UAX #14 line breaking |
| `std/unicode/collation.hydro` | `sort_key`: Unicode Collation Algorithm (UCA) |
