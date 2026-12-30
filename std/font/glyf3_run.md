# GLYF 3 horizontal runs

Import `std/font/glyf3_run.hydro` and emit its `text`, `std/unicode.hydro`'s `text_props` and `rodata_props`, `std/unicode/norm.hydro`'s `text` and `rodata`, and the usual GLYF 3 reader regions. No renderer, allocation or global cache is involved.

1. `font.init` each immutable face, then `runs.prepare` one `Source` with `face.count` caller-owned `Box` records per face. This caches conservative outline/control-point bounds, including linked components. Keep those arrays and pack bytes alive for shaping. Source array indices are face IDs; glyph IDs are one-based within the face.
2. Supply `Scratch` with parallel `Span` and `font.Placement` arrays and `Run` with a separate `Glyph` array. One entry per UTF-8 byte in each suffices. `shape` consumes a `Request`; ppem, positions, advances and boxes are signed-coordinate 26.6 pixels, positive y down relative to the baseline. Only consume output on `font.OK`. Short storage returns `NO_SPACE`, invalid text `BAD_TEXT`, and an unresolved whole cluster `MISSING`. Retry with more storage or a different fallback chain; no partial run is published. Scratch and input bytes can be reused immediately.
3. `Run.items` is in visual paint order. Add each item's `x + offset_x` and `offset_y` to the line origin. `logical` measures the line, `ink` bounds painted geometry (`present=false` for no ink). `start..stop` is a half-open source byte range shared by all marks on the base. `x_to_caret` returns byte and trailing affinity; pass both to `caret_to_x` to distinguish coincident bidi boundaries. No stops inside clusters or ligatures. `break_after` is an opportunity, not wrapping policy.

The built-in `segment` handles Unicode mark categories, virama-linked consonants, paired flags, emoji modifiers/ZWJ, common space, hyphen and CJK breaks, basic Hebrew/Arabic and Latin directional runs, numbers, and standard Arabic Presentation Forms-B when mapped. It is not full UAX 9/14/29 or OpenType shaping. For other scripts, controls or language-specific breaks, supply contiguous nonempty UTF-8 spans covering the paragraph to `layout` with resolved embedding `level`, `break_after` and optional contextual `alternate` scalar (zero for none). Layout consumes and reorders scratch. GLYF sequence mappings take precedence over contextual alternates. Keep selection, wrapping and IME policy outside the run.

Key cached runs by input bytes, base direction, resolved spans, size and ordered source generation. Increment the caller's generation on any face, mapping, page or fallback-order change. A run retains only its own output array and generation, not the request or source bytes. Use the same immutable face order and generation for painting.

## Optional distance assets

Generate from the final face **before** embedding:

```sh
python3 -m tools.glyf atlas face.glyf --face 0 --format a8 --ppem 16 --padding 1 --packed -o small.glyfa
python3 -m tools.glyf atlas face.glyf --face 0 --format mtsdf --ppem 48 --distance 4 --padding 5 --packed -o large.glyfa
```

Keep the A8 page for small text. For optional native embedding reserve one more directory entry in `glyf3_pack.init`, copy the original sections unchanged, call `glyf3_pack.mtsdf(pack, index, face, bytes, length)` once per selected face and check status before `finish`. The optional `MTSD` section contains one complete checksummed GLYA. `font.init` validates it and exposes `face.mtsdf` (nil page if absent). Older strict readers and the Python tooling require the unextended pack; use sidecars via `font.init_atlas` for interchange. Never pair assets by glyph count alone.

Tile `left,top` include gutters and are added to the baseline origin in page pixels. Scale by requested ppem / page ppem. Median RGB encodes signed distance `(median / 255 - 0.5) * 2 * distance` in texels; alpha is true distance, not opacity. Padding must cover the positive distance range. No change to advances, kerning or outline data is involved. Without a distance page, use coverage or `font.outline`/`next_command` with the same resolved face and glyph IDs for vector rendering.
