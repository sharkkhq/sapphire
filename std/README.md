# Sapphire standard library

Find a routine by what it does, check its signature, then choose which code to include. The library separates data layouts, freestanding algorithms and platform services so a parser need not bring an OS runtime into your image.

## Find a symbol

From the repository root:

```sh
make
./sapphire inspect api --search display_width
./sapphire inspect api std/unicode.hydro --filter display_width
```

The first query locates [the Unicode module](unicode.hydro). The second shows `display_width(cp: u32): i64`: the argument is one code point, not a UTF-8 byte string. For a domain rather than a symbol, try `./sapphire inspect api --filter bifrost`.

## Choose a dependency

| Need | Layer | Start here |
| --- | --- | --- |
| Constants, wire layouts, ABI definitions | L0: data definitions only | [Platform ABIs](abi/), [Bifrost types](bifrost/types.asm) |
| Algorithms with caller-owned storage | L1: freestanding | [Parsing](parse.hydro), [JSON](json.hydro), [collections](ds/), [math](math/) |
| Files, time, I/O or executable startup | L2: platform services | [OS facades](os/), [host executable](host_exe.asm) |

Import the canonical `.hydro` or handwritten `.asm` path under a local alias. An import emits no bytes. In an assembly root, explicitly `emit` the required regions, including any data the code references. The [first program](../README.md#run-your-first-program) shows this with [OS I/O](os/io.asm). For transitive selection see [link plans](../docs/link-plan.md).

Before calling, check register roles and clobbers for the [target ABI](../docs/abi-profiles.md). For an optimized kernel, check its `requires=` features and select a supported path using [CPU detection](arch/cpu.asm). The [SIMD specification](../docs/simd-spec.md) explains feature gates and scalar alternatives.

## Render with Bifrost

Start with [Ergo](bifrost/ergo.asm) for scenes and UI or [Core](bifrost/bifrost.asm) for explicit work submission. The [capability guide](../docs/bifrost.md) separates shader targets from driver support. For older code, the [draw2d to Bifrost migration](../docs/draw2d-to-bifrost-migration.md) maps operations, pixel strides, byte pitches and blending differences.

For fonts, choose the [GLYF 3 reader](font/glyf3.hydro) and [texture page format](../docs/glyf-v3.md), or the [GLYF v2 service](font/glyf.hydro) for existing packs. See the [atlas example](../examples/glyf/atlas.hydro) for the rendering boundary.

## Maintain a module

Follow the [library invariants](AGENTS.md). After changing a module, run `./sapphire std-manifest --write` to refresh the [manifest](manifest.toml) and indexes together. Verify with `./sapphire std-manifest --check` and the module's focused test in [tests](../tests/).
