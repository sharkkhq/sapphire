# Sapphire Freestanding Standard Library (`std/`)

`std/` is a strictly optional collection of **634** assembly modules for **AArch64**, **x86-64**, and **i386**.

## Core Principles

- **Strictly optional**: zero mandatory startup code, zero runtime, zero implicit mutable state, zero mandatory allocator, zero implicit OS dependencies, zero automatic binary placement, zero mandatory symbols.
- **Explicit layout via `import` / `region` / `emit`**: importing a `std/` module advances `$` by **0 bytes**. Code and data are emitted only where the program explicitly writes `emit <mod>.<region>`.
- **Lexical per-module aliases**: `import "path" as alias` binds `alias` only within the importing file. Independent modules may reuse the same alias for different targets, or import the same module under different aliases; de-duplication by canonical path ensures each module is loaded once.
- **Deterministic resolution**: `import "std/..."` resolves automatically relative to the `sapphire` executable (overrideable via `-S`/`--std <DIR>`), eliminating `-I .` boilerplate. Project root is discovered from the nearest `sapphire.toml` walking upward from the invocation directory (or the invocation directory itself), with optional `[packages]` entries (`name = "relative/path"`). File-relative paths and explicit `-I`/`--include` directories are searched deterministically with no hidden environment variables.
- **Single portable import path**: consumers write identical `import` lines and symbol names across AArch64 and x86-64; each architecture uses its own native instruction idioms internally.

## Layer Model (3 Layers, 634 Modules)

| Layer | Count | Responsibility | Allowed deps |
| :--- | ---: | :--- | :--- |
| **L0 — Constants & Layouts** | 51 | 0-byte ABI definitions, wire structs, register tables, enums, arch constants, vtable layouts | none |
| **L1 — Freestanding** | 462 | Pure routines: core, allocators, math (scalar & opt-in SIMD), parsing, crypto, codecs, compression, audio, image, draw2d, font, scene, video, IR, JIT, Unicode, hardware, USB, shader lowerers & software backends | L0, L1 |
| **L2 — OS & GPU Runtimes** | 121 | Linux/macOS/Win32 syscalls & façades, cross-OS I/O/fs/net/thread/window, `https`, storage WAL/KKV/atomic publish, GPU backends/selectors/swapchains/RHI/WSI, Bifrost drivers, optional OS-backed regions (`bytebuf`/`slab`/`arena_vm`/`jit_slab`) | L0–L2 |

CPU ISA capabilities (scalar GP vs. `asimd`, `sse2`, `sse41`, `avx`, `avx2`, `fma3`, `shani`) are **orthogonal to dependency layers** and declared directly on `region` blocks via `requires=<feat>[+<feat>...]` and checked statically by `sapphire check` (`cpu-feature-mismatch` and `--no-simd`).

Modules declare `module_version M, m, p` outside any `region`.

## Modules by Domain Directory

| Directory | Modules | Layer mix | What lives there |
| :--- | ---: | :--- | :--- |
| `std/` (root) | 24 | L0 1 · L1 21 · L2 2 | `types`, `mem`, `mem_simd`, `scan`, `str`, `unicode`, `fmt*`, `parse`/`json`/`toml`/`cli`/`regex`, `algo`, `atomic`, ELF64/Mach-O/PE32+ headers & parsers, `ffi`, `io`, `host_exe` |
| `abi/` | 25 | L0 25 | Linux, Darwin, Win32, PE64, ELF64, Mach-O, UEFI, PCI, DRM, DXG, NVIDIA RM, Vulkan, D3D12, DXGI, window/Wayland/X11, Ruby audio, hypervisor & sandbox (`kvm`, `vfio`, `sandbox`, `hvf`, `whpx`) ABI layouts |
| `alloc/` | 6 | L1 3 · L2 3 | `arena` (linear bump), `arena_vm` (VM-backed growable arena), `immix` (mark-region allocator), `jit_slab` (executable JIT code slab), `slab` (lock-free ABA-safe pool + optional OS `vm`), `seg` (32-bin segregated free-list) |
| `arch/` | 5 | L0 3 · L1 2 | `aarch64`, `x86_64`, `riscv64` arch constants, `cpu` (hardware/OS SIMD capability probe), `dispatch` (GP runtime selector) |
| `audio/` | 29 | L0 2 · L1 27 | [Whismur parallel mixer](audio/whismur.md), WAV/AIFF/AU/FLAC/MP3/Vorbis/Ogg/Opus/QOA, PCM, DSP, mixer, resampler, spatial, spectrum, SIMD kernels |
| `bifrost/` | 29 | L0 1 · L1 18 · L2 10 | Bifrost graphics/compute API, Ergo scene/asset/pack/post/anim/UI2D modules, CPU wave interpreter, AMD/Adreno/Intel/NVIDIA/Metal/CPU drivers, swapchain & present |
| `compress/` | 33 | L1 33 | DEFLATE/GZIP/DEFLATE64, LZ4 frames, Zstd, Brotli, BZIP2, LZMA, LZFSE, Snappy, LZO, Corphish (8), legacy codecs (10) |
| `crypto/` | 80 | L1 76 · L2 4 | SHA-2/3, BLAKE2/3, AES-GCM, ChaCha20-Poly1305, Argon2/bcrypt/scrypt, P-256/384/521, Ed25519/X25519/Curve448/secp256k1, RSA, ML-KEM, Ascon, Noise, X.509, CSPRNG, classical (7) & legacy (24), OS random backends |
| `display/` | 3 | L1 3 | DisplayPort DPCD, EDID/CEA-861, Intel display engine helpers |
| `draw2d/` | 11 | L1 11 | Premultiplied ARGB8888 compositor (`blit`, `surface`), `blur`, `sdf`, `color`, `tonemap`, `atlas`, `icon`, `geom` (Q16.16/rects), `motion` (easing & spring curves), `pixel` (SIMD pixel kernels) |
| `ds/` | 17 | L1 16 · L2 1 | `hashmap`, `bytebuf`, `interner`, `spsc`, `seqlock`, `bitset`, `freelist`, `heap`, `lru`, `mpmc`, `omap`, `rangemap`, `slotmap`, `cow_trie`, `egraph`, `outbuf`, `vec` |
| `enc/` | 8 | L1 8 | `bitstream`, `codec` (hex/base64/etc.), `fse`, `huffman`, `range_coder`, `rans`, `transforms`, `varint` |
| `exe/` | 3 | L1 3 | EXE1 format, loader and signer |
| `font/` | 6 | L1 6 | [`glyf3`](font/glyf3.hydro) and [`glyf3_draw`](font/glyf3_draw.hydro) (GLYF 3 outlines, runs, atlas and software drawing), [`glyf`](font/glyf.asm) (GLYF v2 packs, metrics, rasterizer and cache), `ttf` (TrueType/OpenType rasterizer), `font5x7` (bitmap HUD font), `boxdraw` (Unicode box/block/Braille/Powerline) |
| `gpu/` | 88 | L0 12 · L1 40 · L2 36 | ShaderIR, SPIR-V (`spirv_spec`, `spirv_emit`, `spirv`, `spirv_v2`), DXIL, MSL, AMD RDNA2/3, Adreno A7xx ir3, Intel Gen9–Xe2, NVIDIA SM30–SM89 SASS, Vulkan (`vk/`), D3D12 (`d3d12/`), bindless RHI (`rhi/`), DRM/DXG/backend runtimes & selectors, swapchain, CPU SIMD waves |
| `hash/` | 16 | L1 16 | CRC engines/CRC32/CRC32C, Adler-32, Fletcher, FNV, SipHash, xxHash, CityHash, WyHash, SpookyHash, Murmur3, rolling/fuzzy hashes, checksums |
| `hw/` | 14 | L0 1 · L1 13 | PCI, NVMe, AHCI, ACPI (`acpi`, `acpi_build`), FDT (`fdt`, `fdt_build`), IOMMU, VirtIO/VirtIO-GPU, MII, NICs (`e1000e`, `igb`, `r8169`) |
| `i386/` | 5 | L1 1 · L2 4 | `heap`, `async_file`, `lock`, `net`, `proc` |
| `image/` | 40 | L0 1 · L1 39 | Unified 28-format image codec suite (`types`, `pixel`, `image`, PNG/APNG, JPEG + `jpeg_core`, QOI, BMP, GIF, TGA, PNM, WebP/VP8, TIFF, EXR, HDR, DDS, KTX, ASTC, ETC, PVR, PKM, PSD, FITS, JPEG-LS, ICO, PCX, SGI, XBM, Farbfeld, ICC), GPU texture container/block codecs (`tex`, `tex_codec`, `tex_mip`), P6 readback (`ppm`), procedural RGBA8 (`proc`), image scaling (`scale`), HDR post-processing (`hdr_post`) |
| `ir/` | 1 | L1 1 | `semir` shared semantic IR, normalized roles, SSA folding |
| `jit/` | 3 | L1 3 | `codebuf` (code buffer & relocatable patcher), `x64` (x86-64 JIT emitter), `a64` (AArch64 JIT emitter) |
| `math/` | 20 | L1 20 | Scalar/GP math (`math`, `ops`, `fixed`, `f16`), arbitrary-precision & algebraic (`bigint`, `bigrat`, `poly`), IEEE-754 & soft-float (`float64`, `f64_bits`, `softfp`), 3D math (`math3d*`, `math3d_f64`), 2D polygons (`poly2d`), procedural noise (`noise`), SIMD slice math (`vec_f16`, `vec_f32`, `vec_f64`, `gemm`, `geom`) |
| `net/` | 28 | L1 23 · L2 5 | DNS, HTTP/1.1 + chunked, URL, WebSocket, TLS 1.3 record & engine, IPv4/6, DHCPv4, wire packets, checksum, PCAP/PCAPNG, RSS, JSON-RPC MCP (`mcp`), RFB/VNC (`rfb`), GDB RSP (`gdb_rsp`), cross-OS `https` |
| `os/` | 50 | L0 2 · L1 1 · L2 47 | Cross-OS façades (`fs`, `io`, `net`, `proc`, `sync`, `thread`, `time`, `vm`, `poll`, `watch`, `window`, `dialog`, `audio`, `pool`, `config_dir`), Linux/Darwin/Win32 backends, epoll/kqueue, pty, `sandbox_linux`, Wayland/X11, XKB, fonts |
| `parse/` | 5 | L1 5 | ASN.1, PEM, RIFF, TIFF IFD scanners |
| `regex/` | 3 | L0 1 · L1 2 | Regex compile/exec/types module split |
| `scene/` | 23 | L1 23 | `gltf` / `gltf_export`, `material` (`.kmat`), `pbr_bsdf`, `mesh`, `mesh_topo`, `uv_mikk`, `skin_ik`, `bvh2`, `bvh_anim`, `env_sky`, MEX (`mex`, `mex_mat`, `mex_filter`, `mex_text`), 3D formats (`obj`, `stl`, `ply`, `vox`, `spz`, `threemf`, `usda`, `blend`) |
| `storage/` | 9 | L1 5 · L2 4 | `spk`/`sidx` asset packs, `tar`, `zip`, `wal`, `kkv` durable KV, `atomic_publish`, GPT partitions |
| `time/` | 4 | L1 4 | ISO-8601/RFC-2822 dates, `calendar`, `tzif` timezone transitions, monotonic/realtime timers |
| `tui/` | 4 | L1 3 · L2 1 | ANSI/VT100, double-buffered grid terminal, VT parser, Linux raw terminal |
| `unicode/` | 3 | L1 3 | `case` (case folding/mapping), `norm` (NFC/NFD normalization), `props` (Unicode general categories & character properties) |
| `usb/` | 5 | L1 5 | USB descriptors, HID report parser, hub, MSC bulk-only, xHCI TRB/contexts |
| `vex/` | 4 | L1 4 | `parse`, `rast`, `vex`, `vpk2` |
| `video/` | 2 | L1 2 | `y4m` (streaming YUV4MPEG2 4:2:0 encoder), `gif_anim` (streaming multi-frame GIF89a encoder) |

## Pay-for-What-You-Use Regions

Importing any module emits 0 bytes; emit only the regions you need:

- **Split codecs**: `storage/{spk,sidx}`, `image/{tex,tex_codec}`, and `scene/{mex,mex_filter}` separate `region decode`, `region encode`, and shared `region text`, so read-only binaries never pull encoder bytes. `scene/mex_mat`, `scene/mex_text`, and `image/tex_mip` expose `text` (and `rodata` where needed).
- **Modular Ergo façade**: `std/bifrost/ergo.*` exposes fine-grained regions (`math`, `tex2d`, `tex`, `geo`, `gltf`, `core`, `ui2d`, `post`, `anim`, `debug`, `assets`, `pack_spk_deps`, `pack_tex_deps`, `pack_mex_deps`, `pack_deps`) that `emit_once` only their transitive dependencies. `ergo_pack`/`ergo_assets`/`ergo_anim`/`ergo_post`/`ergo_debug` are individually emittable modules.
- **Opt-in SIMD via `requires=`**: Vectorized kernels (`mem_simd`, `scan`, `math/{vec_f16,vec_f32,vec_f64,gemm,geom}`, `draw2d/pixel`, `audio/simd`, `crypto/aes_simd`, and inline `text_avx2`/`text_asimd` regions in `json`, `hash/xxhash`, `crypto/*`, `compress/corphish`) declare explicit `requires=` CPU-feature regions (`requires=asimd` on AArch64; `requires=sse2`, `requires=avx2`, `requires=avx2+fma3` on x86-64). `std/arch/cpu.asm` probes hardware/OS capabilities and `std/arch/dispatch.asm` is a pure GP selector; nothing auto-dispatches. See [docs/simd-spec.md](../docs/simd-spec.md).
- **Executable headers**: `elf64_exe`, `macho64_exe`, and `pe64_exe` emit strict W^X headers via parameterized region templates.

### GLYF 3 fonts and texture pages

[GLYF 3](../docs/glyf-v3.md) has a separate, six-ABI reader. Import `std/font/glyf3.asm` for zero-copy lookup, path iteration, placement and GLYA texture pages. Add `std/font/glyf3_draw.asm` for clipped CPU drawing without a glyph cache. See [the source font](../examples/glyf/signal.glyft), [Bifrost adapter](../examples/glyf/atlas.hydro) and [native example](../tests/test_std_glyf3.sh). Build fonts offline with `python3 -m tools.glyf build`.

### GLYF v2 text

Import `std/font/glyf.asm` as `font` for packed fonts, or `std/font/ttf.asm` for raw TrueType files. GLYF uses six GP argument registers and supports all profiles except `win64_x64`. Emit `font.text` and the `text` and `rodata` regions of `std/math/fixed.asm`, `std/draw2d/color.asm`, `std/compress/deflate.asm` and `std/hash/crc32c.asm`.

`font.init` validates a pack and borrows its immutable bytes and a separate writable cache of at least `font.MIN_CACHE_BYTES` for the lifetime of the caller-owned `font.Service`. Use `font.init_trusted` only for previously validated, immutable bytes: it skips CRC and outline checks. `font.measure_text` returns width and `font.draw_text` returns final pen X, both in 26.6 pixels.

`emit font.default_pack` optionally embeds [Inter and Roboto Mono](font/FONTS_LICENSE.txt) from `std/font/fonts.glyf` at `font.pack_start` through `font.pack_end` (exclusive). See [the standalone example and regression test](../tests/test_std_glyf.sh).

## Manifest, Discovery & Verification

- **Manifest**: `std/manifest.toml` is generated by `./sapphire std-manifest --write` and records `stdlib_version`, `stdlib_merkle`, and per-module deterministic `version`, `layer` (`L0`/`L1`/`L2`), and `blake3` digest for every module. CI enforces `./sapphire std-manifest --check` (alongside generated `std/manifest.kidx` and `std/api.kidx`; never edit these by hand).
- **Discovery**: `./sapphire inspect api --search <sym>` (fast Merkle-verified index), `./sapphire inspect api --filter <q>`, `./sapphire inspect api std/<mod>.asm [--json]`, and `./sapphire inspect api <file.asm>`.
- **Tests**: `make test-std` (`tests/test_std.sh`), `make test-simd`, `make test-gfx`, `make test-gpu`, plus targeted `tests/test_std_*.sh` and `tests/test_crypto_net.sh`.

### Unified Cross-OS Façades

`std/os/{fs,io,net,proc,sync,thread,time,vm,poll,watch,window,audio,pool,config_dir}.asm`, `std/crypto/random.asm`, and `std/net/https.asm` dispatch at assembly time via `if_abi` to the active target's OS backend (`linux`, `darwin`, `win32`) with zero runtime overhead. Header templates `std/elf64_exe.asm`, `std/macho64_exe.asm`, and `std/pe64_exe.asm` provide linker-free executable layouts.

## Target & GPU Suffix Resolution

When assembling with `-t`/`--target <TARGET>` and/or `-G`/`--gpu <GPU>`, `import` automatically resolves target-specialized module variants when present (falling back to the base filename):
- `import "std/math/math3d.asm" as m3d` resolves to `std/math/math3d_abisysv_x64.asm` under `--target sysv_x64`.
- `import "std/gpu/backend.asm" as gpu` resolves to `std/gpu/backend_gpuamd_rdna2.asm`, `std/gpu/backend_gpuamd_rdna3.asm`, `std/gpu/backend_gpuadreno_a7xx_abiaapcs64.asm`, or `std/gpu/backend_gpuadreno_a7xx_abiwin64_a64.asm` based on `--gpu` and `--target`.

## Calling & Return Conventions

All callable routines follow the platform native C ABI (**AAPCS64** / **Win64 ARM64** on AArch64, **System V AMD64** / **Microsoft x64** on x86-64) and use one of three canonical return conventions:

| Convention | AArch64 | x86-64 | Semantics |
| :--- | :--- | :--- | :--- |
| **Single value** | `x0` | `rax` | Direct result |
| **Value + success boolean** | `x0, x1` | `rax, rdx` | `ok = 1` on success; `ok = 0` on failure with value explicitly set (usually `0`) |
| **Raw Linux syscall result** | `x0` | `rax` | Preserves raw kernel return value (`>= 0` or `-errno`) |

Every routine documents its convention, inputs, outputs, clobbers (registers + flags), stack usage, memory effects, preconditions, and calls.

## Additional Documentation

- [docs/simd-spec.md](../docs/simd-spec.md) — Freestanding SIMD specification, CPU feature model, and IEEE-754 guarantees
- [docs/README.md](../docs/README.md) — Categorized index of all repository documentation
- [docs/json-and-parse.md](../docs/json-and-parse.md) — `std/parse.asm` and `std/json.asm` (RFC 8259)
- [docs/material-and-gltf.md](../docs/material-and-gltf.md) — `std/scene/material.asm` (`.kmat`), `std/scene/gltf.asm`, and `std/image/{proc,qoi,tga}.asm`
- [docs/portable-gpu-shaders.md](../docs/portable-gpu-shaders.md) — `shader ... end`, `std/gpu/shader_ir.asm`, and multi-GPU lowering backends
- [docs/spk-spec.md](../docs/spk-spec.md), [docs/tex-spec.md](../docs/tex-spec.md), [docs/mex-spec.md](../docs/mex-spec.md), [docs/corphish-spec.md](../docs/corphish-spec.md) — container & compression formats
