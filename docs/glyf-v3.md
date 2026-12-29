# GLYF 3: declarative font and texture interchange

This is the draft wire specification implemented by `tools/glyf/` and
`std/font/glyf3.hydro`. It does not change the GLYF v2 reader, default pack,
or its rendering contract. Version numbers are not interchangeable.
No table contains instructions, external references, or executable hints.

## Native interchange

Build the standalone Sapphire/Hydro CLI with `make glyf`. These commands run
without Python. Start with an SVG icon or a compiled v3 pack (not the bundled
v2 file). `import` selects binary or editable output by file extension:

```sh
./glyf import alert.svg --char '!' -o icon.glyf
./glyf inspect icon.glyf
./glyf export icon.glyf --char '!' -o roundtrip.svg
./glyf inspect signal.glyf
./glyf inspect collection.ttc --face 1
./glyf export signal.glyf --char A -o letter.svg
./glyf export signal.glyf --glyph 6 --face 0 -o alert.svg
./glyf svg-to-vex alert.svg -o alert.vex
./glyf import alert.svg --char '!' -o alert.glyft
./glyf import alert.vex -o icon.glyft
```

Faces are zero-based, glyph IDs one-based and decimal. `--char` accepts one
UTF-8 scalar. The export budget defaults to 1,000,000 expanded operations
(`--budget N`). Inspection checks the selected GLYF face or the SFNT/TTC
directory and table ranges; it does not validate OpenType table contents.
The CLI checks generated VEX with `std/vex/vex.asm` before opening the output.

- `std/font/sfnt.hydro`: `open`, `select_face`, `find_table` borrow the input.
  TTC 1.0 and 2.0 use file-relative offsets, including shared tables.
- `std/font/glyf3_svg.hydro`: `write_face` takes a validated face and caller-owned
  `Node` array. The smaller of glyph ID and expansion cost bounds stack entries.
  `write` is a convenience wrapper with 64 entries. Closed paths, translated
  components, fill rules, default palette layers and current color are supported;
  open contours are rejected. The canvas is advance by line height (units for
  nonpositive advances), baseline at ascent. This exports artwork, not metadata.
- `std/font/glyf3_pack.hydro`: `init` reserves a directory for the declared
  face and section counts. Call `section` in payload order, fill the returned
  spans, then `finish` to seal the section and directory checksums. Nil output
  measures the layout. For payloads whose lengths depend on serialization,
  `begin_payload` and `end_payload` stream into the pack's remaining space.
  Validate face semantics separately with `glyf3.init`.
- `std/font/glyf3_meta.hydro`: static-face JSON helpers for names, layers and
  the META envelope. Supply extras in lexical order (`next_index` walks numeric
  suffixes in lexical order), then names in glyph order. `Name.ordinal` is zero
  for a literal name, otherwise one plus the decimal suffix. UTF-8 names are
  quoted and escaped; ASCII control characters are rejected.
- `std/font/glyf3_convert.hydro`: `sfnt` converts static TrueType outlines in
  two passes (nil output measures; the caller supplies the final buffer). It
  prefers Unicode cmaps over Windows Symbol, validates ordered, unique codepoint
  ranges and complete coordinate streams, and supports scaled or unscaled
  component offsets. Composite expansion is limited to 32 levels and 1024
  component expansions per glyph; malformed data and arithmetic overflow return
  `INVALID`.
- `std/font/glyf3_icon.hydro`: `write` compiles one layered icon to a v3
  pack, including metadata, outline deltas, layer costs and CRC32C. The CLI
  selects this path for `.glyf` output. For VEX input, call `glyf3_vex.read_icon`
  with a zeroed `Icon` to size the `parts` and `paths` arrays, allocate `count`
  parts and `length` bytes, then call again. Each returned part owns its paint
  bytes; keep the parts array at a stable address.
- `std/vex/geometry.hydro`: `Sink` receives a canvas and painted shapes in
  top-left coordinates. Events are borrowed during the callback. The first
  callback error stops delivery. Open filled contours close on move or shape end.
  `std/vex/filled.hydro` consumes immutable, previously validated VEX using
  `std/vex/scan.asm` (exact decimal millionths, before renderer Q16 rounding).
- `std/font/glyf3_source.hydro`: `init` directs the sink to an `Icon` or to
  GLYFT. For GLYFT, measure with nil output, call `finish` and use `out.length`
  as the split for the writing pass. This writes outlines and layers in parallel
  without replaying the input for layer declarations.
- `std/font/glyf3_vex.hydro`: `import_icon` validates VEX text and emits an
  editable GLYFT face with one mapped `icon` (CLI default U+E000). Canvas
  height sets units and baseline; width sets advance. Supports solid/current
  layers, winding, opacity (nearest byte), push/pop, integral translations,
  rectangles, polygons and absolute long-form move/line/quad/cubic/close paths.
  Filled contours close implicitly. Fractional or out-of-range design coordinates,
  strokes, arcs, other transforms and unsupported operations are rejected.
  The CLI validates VEX once. For SVG, `document.read_filled` streams directly
  to the same sink without constructing VEX text. Coordinates must be integral
  before formatting. The import subset is narrower than `svg-to-vex`.
- `std/svg/document.hydro`: `convert` lowers a static SVG subset to VEX text.
  Supports paths including relative/smooth curves and arcs, basic shapes, groups,
  viewBox (`none` or centered meet), solid/current paints and stroke styling.
  Geometry is rounded to four decimal places and viewBox scales to six.
  Unsupported features include CSS sheets, referenced paints, masks, clipping,
  text, external resources and group translucency. Input is limited to 16 MiB
  and 32 levels of nesting. This is not a general XML processor.

All writers accept nil output for exact sizing. Keep input immutable and
separate from output; discard partial output on error. Emit each module's text
and its rodata when present; see `tools/glyf/main.asm` for dependencies.

## Using the Python reference tools

From the repository root, with Python 3.10 or newer:

```sh
python3 -m tools.glyf build examples/glyf/signal.glyft -o signal.glyf
python3 -m tools.glyf check signal.glyf
python3 -m tools.glyf inspect signal.glyf
python3 -m tools.glyf dump signal.glyf -o roundtrip.glyft
python3 -m tools.glyf compare signal.glyf roundtrip.glyft
python3 -m tools.glyf shape signal.glyf 'AV VV'
python3 -m tools.glyf render signal.glyf 'AV VV' --ppem 72 --axis weight=550 -o run.png
python3 -m tools.glyf specimen signal.glyf --palette dark -o specimen.png
python3 -m tools.glyf subset std/font/fonts.glyf --text 'AVATAR' -o small.glyf
python3 -m tools.glyf atlas small.glyf --face 0 --format mtsdf --packed -o small.glyfa
python3 -m tools.glyf export signal.glyf --glyph alert --format vex -o alert.vex
python3 -m tools.glyf import alert.vex -o icon.glyft
```

`build`, `subset` and `optimize` write v3. `--axis NAME=INTEGER` bakes a static
instance; `--flatten` also expands outline components. Subsetting keeps `.notdef`,
matching sequences and the transitive closure of components/layers. It retains
aliases of kept glyphs, not necessarily just the scalars in the input string.
`--text-file` reads UTF-8. `optimize` repacks using the shortest supported class
encoding and removes redundant zero class entries, not zero pair exceptions.
`compare` compares canonical font data, not rendered similarity. `inspect` reads
the directory, INFO and META only; it is not a substitute for `check`.

The v2 importer transfers character maps, advances, class or pair adjustments,
quadratic outlines and available naming/license fields. Implied points round
down to integral units. The optional v2 distance cache and v2-specific hinting
are not transferred. Preserve [the bundled license](../std/font/FONTS_LICENSE.txt)
when redistributing derived fonts. The v2 reader remains the rendering reference.

TrueType and CFF import need `fontTools` **only offline**. They use the best
Unicode cmap, static outlines, horizontal and optional vertical advances,
simple `kern`, CPAL and COLR v0, not full OpenType layout. Omitted layout,
variation, paint and hint programs are reported on stderr. VEX and SVG import
accept static filled paths (long move/line/quad/cubic/close), plain rectangles,
solid or current paint, opacity and winding. SVG goes through `tools/svg_to_vex.py`.
Unsupported VEX operations are errors. The resulting `icon` maps to U+E000.
VEX export is one glyph on an advance-by-line-height canvas, not font metadata.

## GLYFT source

See [signal.glyft](../examples/glyf/signal.glyft). A file is UTF-8, one
statement per line. Blank lines and full-line `//` or `#` comments are ignored.
Tokens use POSIX shell quoting **without** expansion or evaluation. The first
statement is `glyf 3`. Blocks close with `end`; indentation is illustrative.
All design coordinates are integers, x right, y up, origin on the baseline.

- `family NAME`, `units N`, `ascent N`, `descent N`, `weight N` before a face
  give defaults. Each `face NAME` may override them. Family defaults to NAME,
  weight to 400 (range 1..1000). Units and ascent are positive, descent is
  positive depth or zero. `meta KEY VALUE` holds arbitrary descriptive strings.
- `glyph NAME [U+HEX ...]` defines a glyph with mandatory `advance X`, optional
  `vertical Y` (default units), `cells 0|1|2`, `caret X` and `fill nonzero|evenodd`.
  Unicode mappings are unique scalar values. A glyph can be unmapped. Names
  beginning with `@` are reserved for classes.
- `move X Y` starts a contour. `line X Y`, `quad CX CY X Y`, or
  `cubic AX AY BX BY X Y` add segments. `close` joins to the start. `open`
  terminates an unclosed centerline for path consumers; the filled reference
  renderer rejects it. `use NAME [at DX DY]` includes a translated outline.
  Components inherit the parent's fill rule. Cycles and nested color layers
  are invalid. Forward references are topologically ordered before assigning IDs.
- `palette NAME` contains `KEY #RRGGBB[AA]` lines. `layer GLYPH PAINT [DX DY [OPACITY]]`
  paints an outline in declaration order, with byte opacity (default 255).
  Paint is `current`, a literal color, or a key available in every palette.
  The default palette is `default` or the lexically first one. Color layers
  replace the parent's monochrome path when present.
- `class NAME GLYPH ...` defines a kerning group. `kern LEFT RIGHT VALUE` and
  `vkern LEFT RIGHT VALUE` address glyph names or two `@CLASS` names. Only one
  active class per glyph per side is allowed, shared across both directions.
  An explicit pair, including zero, wins over the class pair.
- `sequence U+HEX U+HEX ... -> GLYPH` matches two or more scalars. `ligature A B ... -> GLYPH`
  uses the first assignments of previously declared glyphs. Longest match wins;
  output is never rescanned. `anchor KEY X Y` and `mark KEY X Y` match a mark
  to the preceding glyph or the most recent base, first common key in lexical
  order. Attached marks have zero advance and do not interrupt base kerning.
- `axis NAME MIN DEFAULT MAX` defines a design axis. `delta NAME POSITION POINT DX DY`
  in a glyph defines one sparse master; POINT is a zero-based index of an
  explicit point (including controls), or `advance` for horizontal/vertical
  advance. The default has delta zero. Interpolate adjacent knots linearly,
  rounding down, hold endpoints outside the knot interval and add independent
  axis contributions. Bake before expanding components. No topology changes.

## Binary font

All integers are little-endian. Structures are packed, unaligned, without
padding. All offsets and lengths count bytes unless stated otherwise. Files
and offsets fit u32. A CRC is standard CRC32C (Castagnoli, reflected, initial
and final XOR `0xffffffff`). It detects corruption, not authenticity.

The 24-byte header is `"GLYF", u16 version=3, u16 header_size=24, u32 file_size,
u32 face_count, u32 entry_count, u32 directory_crc`. The CRC covers only the
following `entry_count` records. Each 20-byte record is `u32 face, char tag[4],
u32 absolute_offset, u32 length, u32 payload_crc`. Faces are zero-based. Each
(face, tag) occurs at most once. Payloads follow immediately in directory order
without gaps or trailing bytes. This provides a range index for independent
section reads. A conforming writer emits all faces in index order. One-based
glyph IDs index GLYP in declaration/dependency order, zero means missing.
IDs are local to a compiled face revision; rebuild its pages after subsetting.

### Required sections per face

| Tag | Layout |
| --- | --- |
| INFO | `u32 units, ascent, descent, weight; u64 max_expansion` |
| META | Canonical UTF-8 JSON, described below |
| CMAP | Strictly increasing `u32 scalar, glyph` pairs |
| GLYP | Nonempty array of `u32 path_start; i32 advance, vertical; u16 left_class, right_class` |
| PATH | Concatenated glyph paths, byte offsets relative to PATH. First offset zero. The next offset or section end terminates each path. Equal offsets denote empty paths. |

Path opcodes 0..5 are respectively move, line, quad, cubic, close, open, taking
1, 1, 2, 3, 0, 0 point pairs. Each component is a signed delta from the last
encoded x or y (initially zero per glyph, including across contour boundaries).
Map nonnegative `d` to `2*d`, negative `d` to `-2*d-1`. Encode low seven bits
first, bit 7 set on nonfinal bytes, shortest form, at most three bytes. Decoded
coordinates must fit i16. A contour starts with move and ends with close or open.

META is JSON with sorted object keys, no whitespace outside strings, UTF-8
rather than ASCII escaping and no floats. Required keys: `family`, `name`,
`metadata` (string map), `names` (glyph names in ID order), `classes` (ordered
`[name, memberNames]` pairs), `axes` (`name: [min,default,max]`), `palettes`
(`name: {key: hexColor}`), `extras` (nonempty optional fields by glyph name).
Extras use `components: [[name,x,y]]`, `layers: [[name,paint,x,y,opacity]]`,
`anchor` and `mark` maps from name to `[x,y]`, `deltas: [[axis,position,pointString,dx,dy]]`,
`carets: [x]`, `cells: integer`, `fill: "evenodd"`. Omit defaults and empty
lists. The compiler derives binary runtime tables from these records. `check`
rebuilds and compares sections to reject inconsistent data. The native reader
treats META as opaque, never interprets authoring JSON or follows its references.

### Optional sections

- RULE: one byte per glyph, 0 nonzero (default), 1 even-odd.
- ANCH: sorted unique `u32 key, label; i16 x, y` records. `key = 2*glyph` for
  anchors, `2*glyph+1` for marks. Labels are one-based sorted distinct names.
- LINK: one `u64 cost; u32 first, count` per glyph followed by 20-byte links
  `u32 glyph; i32 dx, dy; u32 rgba; u8 kind, opacity; u16 reserved=0`.
  Ranges partition the links in order, first is a zero-based link index.
  Components (kind 0, opacity 255) precede foreground (1) or solid (2) layers.
  Only solids have nonzero paint, encoded `0xRRGGBBAA` in the default palette.
  Every target precedes its parent and must not itself have layers. Cost is
  one plus local path command count plus each referenced cost, with repetitions.
  Reject overflow. INFO contains the exact maximum even when LINK is absent.
- KERN and VERT: sorted unique `u32 left, right; i32 value` pairs. Either both
  IDs are glyphs or both are one-based class IDs with bit 31 set. Zero class
  in GLYP denotes no membership.
- KCLS and VCLS: optional alternative to storing tagged class pairs. `u16 rows`
  followed by `rows+1` cumulative u16 cell offsets starting at zero, then
  packed `u8 column; i16 value` cells. Row `i` (one-based) spans offsets
  `[i-1,i)`, with strictly increasing one-based columns. Absent cells are zero.
  The compiler uses this only when representable and smaller than tagged pairs.
- TRIE: sorted unique `u32 parent, scalar, result` triples. Node numbers are
  one-based row indices, root zero. The parent must precede its child. Result
  zero is a nonterminal; a root child cannot be terminal. Emit breadth first,
  children sorted by scalar. Layout is bounded by input bytes times maximum
  sequence length times binary search cost; no substitution recursion.

## Atlas interchange

`atlas` emits raw row-major bytes plus `<output>.json`, or a single GLYA page
with `--packed`. Each page represents one face, palette and baked instance.
The page header is `"GLYA", u16 version=1, u16 kind, u32 width, height, stride,
ppem, units, distance, padding, glyph_count`. This is followed by one tile per
glyph in ID order: `u32 x, y, width, height; i32 left, top`. Tile positions
include padding, y down. Add left/top to the pen/baseline in pixels. The
remaining `stride*height` bytes are the image, followed by u32 CRC32C of all
preceding bytes. Pair a page only with the exact face used to build it.

Kinds 1..7 are A1, A4, A8, straight sRGB RGBA8, R8 SDF, RGB8 MSDF, RGBA8 MTSDF.
Rows have `ceil(width * bits_per_pixel / 8)` bytes, high bit/nibble first for
sub-byte pixels. Distance and padding are pixels. Distance is zero for bitmap
pages; otherwise `0 < distance <= padding`. Decode signed distance as
`(sample/255 - 0.5) * 2 * distance`, positive inside. Use median RGB for
multi-channel coverage; MTSDF alpha is true distance. The offline generator
approximates curves by line segments. For layered icons use RGBA to retain
paint; distance pages combine visible layer silhouettes. The PNG reference
renderer uses 4x4 sample coverage and linear-light compositing. This is not
the hinted GLYF v2 rasterizer.

## Native usage and verification

Emit `glyf3.text`, `crc32c.text`, `crc32c.rodata`, `codec.text` and
`codec.rodata` from `std/font/glyf3.asm`, `std/hash/crc32c.asm` and
`std/enc/codec.asm`. No pack bytes or mutable globals are implicit. `init`
validates the directory, selected face's CRCs, layout, paths, dependencies,
expansion and indices. Hold backing bytes immutable for all views' lifetimes.
`lookup`, `glyph_metrics`, `outline`/`next_command`, `kerning` expose each stage.
`shape` takes a caller-owned Run with a Placement array, capacity and vertical
flag. Only use results on OK. Clusters are UTF-8 byte spans; advances and offsets
are signed design units. Missing mappings, invalid UTF-8 and insufficient output
space are distinct errors. Allocate at most one placement per input byte.

`init_atlas`, `tile` and `coverage` need no scratch. For software drawing add
`std/font/glyf3_draw.asm` text plus blit text and color text/rodata. `draw_run`
uses a caller-owned ARGB surface with explicit backing length and clip rectangle.
Draw at page ppem; positions truncate toward zero. The [Bifrost example](../examples/glyf/atlas.hydro)
submits scaled A8, SDF or MTSDF quads for an already bound texture. No GPU is
required to build or check fonts. The CLI's `--budget` sets the expanded
sequence-scalar or flattened-command allowance, `--pixels` sets output area.
These are offline policy limits, not wire limits. They do not bound all Python
heap use or total rasterization work.

Run `bash tests/test_std_glyf3.sh` for serialization, reference rendering,
ABI contracts and x86-64/AArch64 execution. The tests include independent
channel signs at corners, true-distance alpha, master normalization, expansion
limits and UTF-8 clustering. Static contracts check ABI and layouts but not
semantic equivalence of the two shapers. A useful VAPOR differential check is
to generate prefix-sharing sequences, attachments and pair exceptions and
compare every placement with `tools/glyf/layout.py`; Defogger traces can check
that clipped writes never leave the declared surface. Use literal UTF-8 in
Hydro fixtures: the current string emitter does not interpret `\xNN` as a byte.

This draft is not a complete international text engine. It does not specify
bidi or script reordering, automatic fallback, runtime variation interpolation,
gradient paints, incremental network patches, mesh generation or domain-specific
math/music layout. The general GLYFT compiler and atlas generator are offline Python tools;
the native runtime consumes their output without Python or OpenType.
