# Transitive Link Plans (`link … as <image>`)

`link` is an opt-in **planning** directive for custom images. It discovers the
regions needed by one or more entry symbols, follows references transitively
through imported modules, and lets the host place only four logical sections:
`text`, `rodata`, `data`, and `bss`. The host keeps control of layout, page
boundaries, startup/footer regions, and writable placement.

```asm
import "app.asm" as app
import "registry.asm" as reg

link app.main as image
// Optional additional roots: registration tables, externally reached callbacks
// link app.main, reg.table as image

emit image.text
emit image.rodata
emit image.data
emit image.bss
```

`link` plans; it emits nothing itself. Every reachable region must be placed by an image section or a manual emit before assembly finishes. A single `link` directive may list
comma-separated roots, and repeated `link … as <image>` directives with the
same image name append roots in declaration order. Root names have the form
`<module>.<symbol>` (or a bare symbol in the current root module).

## Hydro roots

Hosted `main` already drives the same `image` plan as assembly `link ... as image`. Direct Hydro object builds start without the executable host and seed the plan from local `export "c" function` definitions and explicit [C aliases](hydro-language.md#publishing-a-library). Add a top-level `link module.symbol` for an externally reached callback or a data label. It keeps the symbol live without exporting it. Import alone adds no root.

```lua
import "left.hydro" as left
import "right.hydro" as right
import "kernels.hydro" as kernels
import "assets.asm" as assets

emit left.left_code
export "c" plus_one = left.add
export "c" minus_one = right.subtract
link kernels.callback
link assets.colors
```

```sh
sapphire build --emit obj --prune --link-report library.plan library.hydro -o library.o
sapphire check --emit obj --prune --contracts library.hydro
sapphire check --emit obj --no-prune --contracts --check-unemitted library.hydro
```

Use direct `sapphire build`/`check`, not `hydro compile` to a companion. The report describes whole-region discovery **before** routine pruning. Production check uses the same roots and pruning as build; the last command separately checks unplaced or dead code. For an app, omit `--emit obj` and use `main` instead of C aliases.

Object regions keep their own section names, alignment, permissions and `requires=` masks. A top-level `emit` explicitly places a standalone section; it still needs a section class and its outgoing references are traversed. To choose a different section, put `emit left.left_code` inside `region placed, exec, align=32 ... end` instead. `requires=avx2` describes an ISA requirement, not a runtime dispatch guard. `tests/hydro/test_hydro_link_plan_373.sh` compares the report with object sections and exercises both placement styles. `tests/hydro/test_lib_export_aliases_372.sh` compares all six targets' symbol addresses and code bytes with a directly compiled baseline.

## Custom Hydro images

A freestanding `.hydro` root can opt into an explicit executable layout with a
single top-level `image ... end` description. It is separate from the default
`main` convention and from the GUI profile. Use a named entry and ordinary
`link` roots for additional data; each root still uses the planner's section
classification and diagnostics. The root must be built directly with
`sapphire build`/`check` (not `hydro compile` to an assembly companion).

```lua
import "app.hydro" as app
import "layout.asm" as layout
link layout.asset_start
link layout.data_start
link layout.scratch
image
	entry = app.start
	align = 4096
	imports = layout.tables
	import_start = layout.idt_start
	import_end = layout.idt_end
	iat_start = layout.iat_start
	iat_end = layout.iat_end
end
```

`entry` is a local or imported executable symbol. `align` is optional and must
be a power of two, a multiple of the platform page (4096 except Darwin ARM64,
where it is 16384), and at most `0x400000`. The builder places `text`, then an aligned `rodata` section,
then aligned `data` and `bss`. It emits `text_start`, `text_end`,
`rodata_start`, `rodata_end`, `data_start`, `data_end` and `mem_end` as root
labels; `data_end` is the start of BSS and `mem_end` includes its virtual size.
These are ordinary Sapphire address references: use them in explicit assembly
layouts or as label expressions, for example `asset_end - asset_start`.

Use existing typed `region` attributes for explicit section placement:
`exec` for code, `alloc` for read-only data, `write` for initialized writable
data, and `nobits` for BSS. `region asset, alloc, align=64` aligns the emitted
resource; `reserve u8[64]` inside `region storage, nobits` allocates virtual
storage without file bytes. A data root is explicitly live even when no
function refers to it. Explicit `address=` regions are reference-only and
reject overlapping address ranges or file-backed placement before emission.

`imports` optionally names an explicitly placed platform region; on Windows it
must provide `import_start`/`import_end` and `iat_start`/`iat_end` symbol
references for the PE import and IAT directory ranges. Each pair must name labels
in the imports region in ascending order; directory references require `imports`
and are rejected on non-Windows targets. The imports region must be file-backed,
read-only and not `address=`. Without it Windows uses the host's default
`KERNEL32.dll!ExitProcess` tables. Linux has no dynamic imports; Darwin's generic
host header retains `libSystem`. The Linux custom
header uses `elf64_exe.wx3` for RX text, R-only resources and RW data/BSS; PE
uses RX `.text`, R `.rdata` and RW `.data`/BSS, with file-backed data padded to
PE `FileAlignment` (`0x200`) before BSS. Darwin's generic header places
resources in `__TEXT` (RX), with RW `__DATA`/zerofill and read-only `__LINKEDIT`.
The entry and all planned sections are identical to an equivalent explicit
assembly layout; `tests/hydro/test_custom_image_placement.sh` compares bytes,
header ranges, permissions, native imports and entry behavior across all six
profiles, executing the Linux targets when runners are available.

## Planning semantics

- Roots are resolved as ordinary symbols (aliases resolve to their targets).
- Each reachable symbol maps to its owning region. Regions are emitted whole:
  every statement in a planned region is included when `--prune` is off, so
  intra-region references remain valid.
- Reachability follows:
  - all expression references in instruction operands and data items,
  - symbol aliases and constants (walking constant expressions),
  - address-taken functions and jump/registration tables (data relocations),
  - nested `emit` directives stored in region statements (`STMT_EMIT_REG`).
- Planning is target-aware: only statements active under the selected
  `if_arch` / `if_abi` / `if_gpu` / `if_const` branches are scanned.
- Manual placement is separated from traversal: a reachable region placed
  before the plan (`emit <module>.<region>`) is not placed again, but its
  pre-emit statements remain part of link traversal, including nested `emit`
  chains. Its private dependencies are still discovered and classified exactly
  as if the region had been planned; ambiguous dependencies remain diagnostics.
- Diamond dependencies are deduplicated by region: a shared region is emitted
  once, and the repeated reference count is reported as `dedup=<n>`.
- `emit <image>.<section>` emits each planned region of that class in
  deterministic first-discovery order. Re-emitting the same section is
  idempotent; regions already emitted manually are skipped, marked `explicit`
  in the report with their owner and inclusion path, and still traversed for
  their outgoing dependencies.
- `--prune` keeps its existing semantics: link roots are seeded as GC roots
  alongside root/startup chunks, exported symbols, parameterized startup
  regions (#252), and address-region bases.

### Section classification

A reachable region is classified into exactly one section before placement:

| Attributes / region name | Section |
| --- | --- |
| `exec` (without `write`/`nobits`/`relro`) | `text` |
| `nobits` | `bss` |
| `write` | `data` |
| `alloc` or `relro` | `rodata` |
| Name fallback (when no explicit attributes): `text`, `rodata`/`rdata`/`relro`, `data`, `bss` | corresponding section |

Conflicting attributes (for example `exec` with `write` or `nobits`), and
regions with no unambiguous class, are **not guessed**. The host must place
such a region explicitly (`emit <module>.<region>`) or add attributes; the
planner diagnoses the region with a source location and inclusion path from the
root. Parameterized regions likewise require explicit `emit` with arguments.

Standard-library modules annotate ordinary split code and read-only data
regions at their source (`exec` for code regions such as `std/unicode.asm`
`text_props`, `std/storage/spk.hydro` `decode`/`encode`, `std/os/linux.asm`
`ipc`, and Bifrost/Ergo code regions; `alloc` for read-only data regions such
as `std/unicode.asm` `rodata_props`). These attributes classify imported
regions without setting permissions on a flat file. Directly emitting a local
region with ELF permission flags in flat output remains an error.
Mixed layout bundles (for example `std/bifrost/ergo.asm` `gltf`, `assets`, and
`pack_*_deps`), executable header/import tables, and parameterized regions stay
unclassified so link plans never infer permissions from arbitrary names.

## Determinism and report

Planning and emission are deterministic for a given target, inputs, and flags.
Repeated builds produce identical planned regions, bytes, and reports.

Pass `--link-report <file>` to write a deterministic text report containing:

- each plan name and root list,
- region ownership (`owner=<module> (<module path>)`),
- selected section class and dedup count,
- the first inclusion path from a root (`path=root <sym> -> <mod>.<region> -> …`).

Example:

```text
link image:  roots=1 regions=3
root app.main
  region app.text owner=app (app.asm) section=text status=planned dedup=0 path=root main -> app.text
  region app.rodata owner=app (app.asm) section=rodata status=planned dedup=0 path=root main -> app.text -> app.rodata
  region cb.text owner=cb (cb.asm) section=text status=planned dedup=0 path=root main -> app.text -> app.rodata -> cb.text
```

## Diagnostics

The planner reports errors (nonzero exit) with source locations and a root
path where applicable:

- unknown root symbol or unresolved alias/reference,
- imported symbol not placed in a named region,
- unclassified or ambiguous region (requires explicit placement),
- parameterized region without explicit emit arguments,
- unknown image section name (expected `text`, `rodata`, `data`, `bss`).

## Compatibility

- Zero-byte imports, manual `emit`, `emit_once`, custom layouts, and existing
  `--prune` behavior are preserved.
- Startup regions (`std/host_exe.asm`, `header_wx`, `start_main`) may be emitted
  manually alongside a linked image; they remain live with `--prune` (#252).
- Manual placement before the first `emit image.<section>` takes precedence and
  is skipped by the planner, while its dependencies still join the plan (for
  example `emit crc.text` before `link crc.hash as image` still plans and emits
  `crc.rodata`). Unrelated manual layout and zero-byte imports remain untouched.
