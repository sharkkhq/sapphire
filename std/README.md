# Sapphire Freestanding Standard Library (`std/`)

`std/` is a strictly optional collection of **506** zero-cost, bare-metal assembly capabilities for **AArch64** and **x86-64** (all 6 ABI profiles).

## Core Principles

- **Strictly optional**: zero mandatory startup code, zero runtime, zero implicit mutable state, zero mandatory allocator, zero implicit OS dependencies, zero automatic binary placement, zero mandatory symbols.
- **Explicit layout via `import` / `region` / `emit`**: importing a `std/` module advances `$` by **0 bytes**. Code and data are emitted only where the program explicitly writes `emit <mod>.<region>`.
- **Lexical per-module aliases**: `import "path" as alias` binds `alias` only within the importing file. Independent modules may reuse the same alias for different targets, or import the same module under different aliases; de-duplication by canonical path ensures each module is loaded once.
- **Deterministic resolution**: `import "std/..."` resolves automatically relative to the `sapphire` executable (overrideable via `-S`/`--std <DIR>`), eliminating `-I .` boilerplate. Project root is discovered from the nearest `sapphire.toml` walking upward from the invocation directory (or the invocation directory itself), with optional `[packages]` entries (`name = "relative/path"`). File-relative paths and explicit `-I`/`--include` directories are searched deterministically with no hidden environment variables.
- **Single portable import path**: consumers write identical `import` lines and symbol names across AArch64 and x86-64; each architecture uses its own native instruction idioms internally.

## Layer Model (4 Layers, 506 Modules)

| Layer | Count | Responsibility | Allowed deps |
| :--- | ---: | :--- | :--- |
| **L0 — Constants & Layouts** | 39 | 0-byte ABI definitions, wire structs, register tables, enums, arch constants, vtable layouts | none |
| **L1 — Freestanding** | 351 | Pure routines: algorithms, math, parsing, crypto, codecs, compression, audio, scalar gfx, IR, hardware & USB | L0 |
| **L1-SIMD — Opt-in SIMD** | 15 | `std/simd/*`, `audio/simd`, `math_f64`, `gfx/material`, x64 SIMD specializations (`gfx/{image,math3d}_abisysv_x64`); explicit `requires=` regions | L0 |
| **L2 — OS & GPU Runtimes** | 101 | Linux/macOS/Win32 syscalls & façades, cross-OS I/O/fs/net/thread/window, `https`, storage WAL/KKV, GPU backends/selectors/swapchains, Bifrost drivers, optional OS-backed regions (`bytebuf`/`slab`) | L0–L1 |

Modules declare `module_version M, m, p` and their layer in the file header. Hybrid `Layer 0/1` headers are counted under L1 because they contain routines; `Layer 1/2` portable cores are counted under L1.

## Modules by Domain Directory

| Directory | Modules | Layer mix | What lives there |
| :--- | ---: | :--- | :--- |
| `std/` (root) | 29 | L0 1 · L1 26 · L2 2 | `types`, `mem`, `str`, `unicode`, `math*`, `fmt*`, `parse`/`json`/`toml`/`cli`/`regex`, `algo`, `arena`/`slab`/`atomic`, ELF64/Mach-O/PE32+ headers & parsers, `ffi`, `io`, `host_exe` |
| `abi/` | 16 | L0 16 | Linux, Darwin, Win32, PE64, ELF64, Mach-O, UEFI, PCI, DRM, DXG, NVIDIA RM, window/Wayland/X11, Ruby audio ABI layouts |
| `arch/` | 2 | L0 2 | `aarch64`, `x86_64` arch constants, registers, paging & vector offsets |
| `alloc/` | 1 | L1 1 | `seg` 32-bin segregated free-list allocator |
| `audio/` | 23 | L0 1 · L1 21 · SIMD 1 | WAV/AIFF/AU/FLAC/MP3/Vorbis/Ogg/Opus/QOA, PCM, DSP, mixer, resampler, spectrum, SIMD kernels |
| `bifrost/` | 28 | L0 1 · L1 17 · L2 10 | Bifrost graphics/compute API, Ergo scene/asset/pack/post/anim/UI2D modules, CPU wave interpreter, AMD/Adreno/Intel/NVIDIA/Metal/CPU drivers, swapchain & present |
| `compress/` | 33 | L1 33 | DEFLATE/GZIP/DEFLATE64, LZ4 frames, Zstd, Brotli, BZIP2, LZMA, LZFSE, Snappy, LZO, Corphish (8), legacy codecs (10) |
| `crypto/` | 79 | L1 74 · SIMD 1 · L2 4 | SHA-2/3, BLAKE2/3, AES-GCM, ChaCha20-Poly1305, Argon2/bcrypt/scrypt, P-256/384/521, Ed25519/X25519/Curve448/secp256k1, RSA, ML-KEM, Ascon, Noise, X.509, CSPRNG, classical (7) & legacy (24), OS random backends |
| `display/` | 3 | L1 3 | DisplayPort DPCD, EDID/CEA-861, Intel display engine helpers |
| `ds/` | 13 | L1 13 | `hashmap`, `bytebuf`, `interner`, `spsc`, `seqlock`, `bitset`, `freelist`, `heap`, `lru`, `mpmc`, `omap`, `rangemap`, `slotmap` |
| `enc/` | 8 | L1 8 | `bitstream`, `codec` (hex/base64/etc.), `fse`, `huffman`, `range_coder`, `rans`, `transforms`, `varint` |
| `gfx/` | 48 | L0 5 · L1 33 · SIMD 2 · L2 8 | 2D/3D scalar stack: blit, color, blur, SDF, TTF/fonts, atlas, geometry, material/glTF, PNG/JPEG/QOI/PPM, TEX/MEX, SPIR-V emit, Vulkan/D3D12/Metal/headless backends & WSI |
| `gpu/` | 74 | L0 10 · L1 36 · L2 28 | ShaderIR, SPIR-V/DXIL/MSL, AMD RDNA2/3, Adreno A7xx ir3, Intel Gen9–Xe2, NVIDIA SM30–SM89 SASS, command/compute/gfx emitters, DRM/DXG/backend runtimes & selectors, swapchain, CPU SIMD waves |
| `hash/` | 16 | L1 16 | CRC engines/CRC32/CRC32C, Adler-32, Fletcher, FNV, SipHash, xxHash, CityHash, WyHash, SpookyHash, Murmur3, rolling/fuzzy hashes, checksums |
| `hw/` | 12 | L0 1 · L1 11 | PCI, NVMe, AHCI, ACPI, FDT, IOMMU, VirtIO/VirtIO-GPU, MII, NICs (`e1000e`, `igb`, `r8169`) |
| `image/` | 30 | L0 1 · L1 29 | Full Hydro-compiled image codec suite (28 format/facade modules + `types`/`pixel`); see below |
| `ir/` | 1 | L1 1 | `semir` shared semantic IR, normalized roles, SSA folding |
| `net/` | 14 | L1 13 · L2 1 | DNS, HTTP/1.1 + chunked, URL, WebSocket, TLS 1.3 record & engine, IPv4/6, DHCPv4, wire packets, checksum, PCAP/PCAPNG, RSS, cross-OS `https` |
| `os/` | 43 | L1 1 · L2 42 | Cross-OS façades (`fs`, `io`, `net`, `proc`, `sync`, `thread`, `time`, `vm`, `poll`, `watch`, `window`, `audio`, `pool`, `config_dir`), Linux/Darwin/Win32 backends, epoll/kqueue, pty, Wayland/X11, XKB, fonts |
| `parse/` | 4 | L1 4 | ASN.1, PEM, RIFF, TIFF IFD scanners |
| `regex/` | 3 | L0 1 · L1 2 | Regex compile/exec/types module split |
| `simd/` | 10 | SIMD 10 | `cpu`, `dispatch`, `mem`, `f16`, `f32`, `f64`, `gemm`, `geom`, `pixel`, `scan` |
| `storage/` | 5 | L1 3 · L2 2 | `spk`/`sidx` asset packs, `wal`, `kkv` durable KV, GPT partitions |
| `time/` | 2 | L1 2 | ISO-8601/RFC-2822 dates, monotonic/realtime timers |
| `tui/` | 4 | L1 3 · L2 1 | ANSI/VT100, double-buffered grid terminal, VT parser, Linux raw terminal |
| `usb/` | 5 | L1 5 | USB descriptors, HID report parser, hub, MSC bulk-only, xHCI TRB/contexts |

### `std/gfx/` vs `std/image/`

- **`std/gfx/`**: the original lightweight/scalar graphics stack — `gfx/{png,jpeg,qoi}.asm` are compact standalone decoders/encoders (PNG depends only on `compress/deflate.asm`; QOI is dependency-free), alongside `gfx/image.asm` (procedural images/format helpers). Use when you want a tiny single-format dependency.
- **`std/image/`**: the full **28-format Hydro-compiled image codec suite** (30 `.asm` modules: 27 format codecs, the `image.asm` facade, `types.asm`, and `pixel.asm`) covering ASTC, BMP, DDS, ETC, EXR, farbfeld, FITS, GIF, HDR, ICC, ICO, JPEG, JPEG-LS, KTX, PCX, PKM, PNG, PNM, PSD, PVR, QOI, SGI, TGA, TIFF, VP8, WebP, and XBM. Generated by Hydro as portable Tier-1 Sapphire assembly.

## Pay-for-What-You-Use Regions

Importing any module emits 0 bytes; emit only the regions you need:

- **Split codecs**: `storage/{spk,sidx}` and `gfx/{tex,tex_codec,mex,mex_filter}` separate `region decode`, `region encode`, and shared `region text`, so read-only binaries never pull encoder bytes. `mex_mat`/`mex_text`/`tex_mip` expose `text` (and `rodata` where needed).
- **Modular Ergo façade**: `std/bifrost/ergo.*` exposes fine-grained regions (`math`, `tex2d`, `tex`, `geo`, `gltf`, `core`, `ui2d`, `post`, `anim`, `debug`, `assets`, `pack_spk_deps`, `pack_tex_deps`, `pack_mex_deps`, `pack_deps`) that `emit_once` only their transitive dependencies. `ergo_pack`/`ergo_assets`/`ergo_anim`/`ergo_post`/`ergo_debug` are individually emittable modules.
- **Opt-in SIMD**: `std/simd/*`, `audio/simd`, and `crypto/aes_simd` declare `requires=` regions (`requires=asimd` on AArch64; `requires=sse2`, `requires=avx2`, `requires=avx2+fma3` on x86-64). `std/simd/dispatch` is a pure GP selector; nothing auto-dispatches.
- **Executable headers**: `elf64_exe`, `macho64_exe`, and `pe64_exe` emit strict W^X headers via parameterized region templates.

### Opt-In SIMD Modules (`std/simd/`)

See [std/simd/SPEC.md](simd/SPEC.md) for the architecture-independent specification of bounds, overlap, ABI aggregate returns, CPU feature independence, and IEEE-754 numerical semantics.

Scalar L1 modules (`mem`, `str`, `math`, `arena`, `fmt`) use integer/GP registers only so they avoid FP/SIMD state; integer-only routines are not inherently interrupt-safe (`stack_max`/`stack_net`, stateless reentrancy, and register preservation are documented independently).

SIMD primitives live in separate L1-SIMD modules under `std/simd/` with explicit CPU feature requirements declared on regions (`requires=...`, reported in `--map` output and checked by `sapphire advise`):
- `region text, requires=asimd` (AArch64) / `requires=sse2` (x86-64) — architectural baseline once FP/SIMD is enabled.
- `region text_avx2, requires=avx2` *(x86-64 only)* — AVX2 without FMA3.
- `region text_avx2_fma, requires=avx2+fma3` *(x86-64 only)* — fused AVX2 + FMA3 kernels (`axpy_fma`, `dot_fma`).

Modules: `cpu` (probe only; never auto-dispatches), `dispatch` (GP runtime selector), `mem` (copy/set/zero/eq/find/count/xor + AVX2), `f16` (exact binary16 <-> f32), `f32`/`f64` (non-fused add/sub/mul/scale/axpy/dot/sum/min/max/l2_norm + AVX2/FMA), `gemm` (matmul/matvec/Q8), `geom` (3D/ray kernels), `pixel` (format/color/filter kernels), and `scan` (byte/substring/Teddy prefilter).

## Manifest, Discovery & Verification

- **Manifest**: `std/manifest.toml` is generated by `./sapphire std-manifest --write` and records `stdlib_version`, `stdlib_merkle`, and per-module deterministic `version` and `blake3` digest for every module. Layer classification is declared in each module header and mirrored by the layer/domain layout above. CI enforces `./sapphire std-manifest --check` (alongside generated `std/manifest.kidx` and `std/api.kidx`; never edit these by hand).
- **Discovery**: `./sapphire api --search <sym>` (fast Merkle-verified index), `./sapphire api --filter <q>`, `./sapphire api std/<mod>.asm [--json]`, and `./sapphire api <file.asm>`.
- **Tests**: `make test-std` (`tests/test_std.sh`), `make test-simd`, `make test-gfx`, `make test-gpu`, plus targeted `tests/test_std_*.sh` and `tests/test_crypto_net.sh`. Native PE32+/Win32 and GPU/Live suites cover static contract proofs everywhere and execute live where the platform allows.

### Unified Cross-OS Façades

`std/os/{fs,io,net,proc,sync,thread,time,vm,poll,watch,window,audio,pool,config_dir}.asm`, `std/crypto/random.asm`, and `std/net/https.asm` dispatch at assembly time via `if_abi` to the active target's OS backend (`linux`, `darwin`, `win32`) with zero runtime overhead. Header templates `std/elf64_exe.asm`, `std/macho64_exe.asm`, and `std/pe64_exe.asm` provide linker-free executable layouts.

## Target & GPU Suffix Resolution

When assembling with `-t`/`--target <TARGET>` and/or `-G`/`--gpu <GPU>`, `import` automatically resolves target-specialized module variants when present (falling back to the base filename):
- `import "std/gfx/math3d.asm" as m3d` resolves to `std/gfx/math3d_abisysv_x64.asm` under `--target sysv_x64`.
- `import "std/gpu/backend.asm" as gpu` resolves to `std/gpu/backend_gpuamd_rdna2.asm`, `std/gpu/backend_gpuamd_rdna3.asm`, `std/gpu/backend_gpuadreno_a7xx_abiaapcs64.asm`, or `std/gpu/backend_gpuadreno_a7xx_abiwin64_a64.asm` based on `--gpu` and `--target`.

## Calling & Return Conventions

All callable routines follow the platform native C ABI (**AAPCS64** / **Win64 ARM64** on AArch64, **System V AMD64** / **Microsoft x64** on x86-64) and use one of three canonical return conventions:

| Convention | AArch64 | x86-64 | Semantics |
| :--- | :--- | :--- | :--- |
| **Single value** | `x0` | `rax` | Direct result |
| **Value + success boolean** | `x0, x1` | `rax, rdx` | `ok = 1` on success; `ok = 0` on failure with value explicitly set (usually `0`) |
| **Raw Linux syscall result** | `x0` | `rax` | Preserves raw kernel return value (`>= 0` or `-errno`) |

Every routine documents its convention, inputs, outputs, clobbers (registers + flags), stack usage, memory effects, preconditions, and calls.

## Data Structures (`std/ds/`)

Portable dual-arch L1 freestanding structures with explicit caller-owned storage and 0 bytes emitted on import:
- `hashmap` (open-addressing `u64 -> u64` with tombstones), `omap` (insertion-ordered), `rangemap` (priority interval map), `lru` (O(1) fixed cache)
- `bytebuf` (growable buffer + endian writers), `interner` (arena-backed stable `u32` IDs), `bitset` (arbitrary-size caller-backed)
- `heap` (binary min-heap), `freelist` (coalescing allocator), `slotmap` (generational O(1) slots)
- `spsc` (cache-line-separated ring), `mpmc` (lock-free Vyukov queue), `seqlock` (strict AArch64/x86-64 barriers)

## Additional Documentation

- [std/simd/SPEC.md](simd/SPEC.md) — Freestanding SIMD specification, CPU feature model, and IEEE-754 guarantees
- [docs/README.md](../docs/README.md) — Categorized index of all repository documentation
- [docs/json-and-parse.md](../docs/json-and-parse.md) — `std/parse.asm` and `std/json.asm` (RFC 8259)
- [docs/material-and-gltf.md](../docs/material-and-gltf.md) — `std/gfx/material.asm` (`.kmat`), `std/gfx/gltf.asm`, and `std/gfx/image.asm`
- [docs/portable-gpu-shaders.md](../docs/portable-gpu-shaders.md) — `shader ... end`, `std/gpu/shader_ir.asm`, and multi-GPU lowering backends
- [docs/spk-spec.md](../docs/spk-spec.md), [docs/tex-spec.md](../docs/tex-spec.md), [docs/mex-spec.md](../docs/mex-spec.md), [docs/corphish-spec.md](../docs/corphish-spec.md) — container & compression formats

## Example

```asm
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "std/os/linux.asm" as linux

org 0x400000

ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
    // Use mem.copy, linux.write_all, linux.exit ...

emit mem.text
emit linux.text

align 0x1000
text_end:
mem_end:
```
