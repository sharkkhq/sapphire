# Kyogre Freestanding Standard Library (`std/`)

`std/` is a strictly optional collection of zero-cost, bare-metal assembly capabilities for **AArch64** and **x86-64**.

## Core Principles

- **Strictly optional**: zero mandatory startup code, zero runtime, zero implicit mutable state, zero mandatory allocator, zero implicit OS dependencies, zero automatic binary placement, zero mandatory symbols.
- **Explicit layout via `import` / `region` / `emit`**: importing a `std/` module advances `$` by **0 bytes**. Code and data are emitted only where the program explicitly writes `emit <mod>.<region>`.
- **Lexical per-module aliases**: `import "path" as alias` binds `alias` only within the importing file. Independent modules may reuse the same alias for different targets, or import the same module under different aliases; de-duplication by canonical path ensures each module is loaded once.
- **Deterministic resolution**: `import "std/..."` resolves automatically relative to the `kyogre` executable (overrideable via `-S`/`--std <DIR>`), eliminating `-I .` boilerplate. Project root is discovered from the nearest `kyogre.toml` walking upward from the invocation directory (or the invocation directory itself), with optional `[packages]` entries (`name = "relative/path"`). File-relative paths and explicit `-I`/`--include` directories are searched deterministically with no hidden environment variables.
- **Single portable import path**: consumers write identical `import` lines and symbol names across AArch64 and x86-64; each architecture uses its own native instruction idioms internally.

## Layer Hierarchy

| Layer | Responsibility | Allowed Dependencies | Modules |
| :--- | :--- | :--- | :--- |
| **Layer 0** | ABI definitions, constants, structs, arch primitives (0 bytes emitted) | None | `std/abi/{elf64,linux,pe64,win32,darwin,window,gex,drm,dxg,wayland,x11}.asm`, `std/arch/{aarch64,x86_64}.asm`, `std/types.asm`, `std/gfx/{dxgi,d3d12,vulkan,spirv}.asm`, `std/gpu/types.asm`, `std/gpu/adreno/{pm4_regs,a7xx_cs_regs,a7xx_3d_regs}.asm`, `std/gpu/amd/{pm4_regs,gfx10_regs,gfx10_3d_regs}.asm` |
| **Layer 1** | Genuinely freestanding routines, atomics, parsers, Unicode/XKB, crypto, CSPRNG, Noise, X.509, TLS 1.3, checksums, compression, data structures, codecs, audio/PNG/QOI, TUI formatting/grids, networking, GPU IR/lowerers, and ELF64/Mach-O/PE32+ templates/parsers | Layer 0 | `std/mem.asm`, `std/str.asm`, `std/unicode.asm`, `std/math.asm`, `std/math_ops.asm`, `std/math_f16.asm`, `std/math_f64.asm`, `std/math_f64_bits.asm`, `std/atomic.asm`, `std/arena.asm`, `std/slab.asm`, `std/algo.asm`, `std/fmt.asm`, `std/fmt_float.asm`, `std/parse.asm`, `std/parse/{asn1,pem}.asm`, `std/json.asm`, `std/toml.asm`, `std/cli.asm`, `std/cli_posix.asm`, `std/elf64_exe.asm`, `std/macho64_exe.asm`, `std/pe64.asm`, `std/pe64_exe.asm`, `std/gex.asm`, `std/ds/{hashmap,bytebuf,interner,spsc,seqlock}.asm`, `std/enc/codec.asm`, `std/hash/crc32c.asm`, `std/compress/{lz4,deflate,zstd}.asm`, `std/audio/wav.asm`, `std/tui/{ansi,term,vt}.asm`, `std/os/xkb.asm`, `std/crypto/{sha256,sha512,blake2b,blake3,argon2,chacha20_poly1305,csprng,fe25519,x25519,ed25519,noise,aes_gcm,p256,rsa_verify,x509}.asm`, `std/net/{dns,http,http_chunked,url,ws,tls13_record,tls13}.asm`, `std/gfx/{ppm,font5x7,icon,blit,boxdraw,ttf,image,image_abisysv_x64,png,qoi,math3d_f64,material,gltf,spirv_emit,vk_rt,d3d12_rt}.asm`, `std/gpu/{mem,shader_ir,spirv}.asm`, `std/gpu/adreno/{pm4,ir3,compute,cmd,gfx}.asm`, `std/gpu/amd/{pm4,rdna,compute,cmd,gfx,cmd_gfx}.asm` |
| **Layer 1 (SIMD)** | Freestanding SIMD routines (requires FP/SIMD unit enabled; explicit CPU feature regions) | Layer 0 | `std/simd/{cpu,mem,f16,f32,f64,gemm}.asm`, `std/gfx/{math3d,math3d_abisysv_x64,mesh}.asm` |
| **Layer 2** | OS interfaces (Linux, macOS & Win32), unified cross-OS façades, syscalls, buffered I/O, filesystem, process/sync/thread, durable storage, event loops, entropy, HTTPS/networking, windowing, hardware GPU runtimes, and swapchains | Layers 0–1 | `std/io.asm`, `std/crypto/{random,random_linux,random_win32}.asm`, `std/net/https.asm`, `std/storage/{wal,kkv}.asm`, `std/os/{fs,net,proc,sync,thread,window}.asm`, `std/os/{linux,linux_fs,linux_proc,sysfont,sync_linux,thread_linux,pty_linux,epoll_linux,net_linux,wayland,x11,linux_window,darwin,darwin_fs,darwin_proc,sync_darwin,thread_darwin,kqueue_darwin,net_darwin,macos_window,win32_io,win32_bufio,win32_fs,win32_proc,sync_win32,net_win32,win32_window,win32_csd}.asm`, `std/gfx/{d3d12_win32,vk_win32}.asm`, `std/gpu/dxg/{rt,win32}.asm`, `std/gpu/drm/amdgpu_rt.asm`, `std/gpu/backend/{adreno_dxg,adreno_win32,amd_drm}.asm`, `std/gpu/backend_gpu*.asm`, `std/gpu/swapchain.asm` |

### Target & GPU Suffix Resolution

When assembling with `-t`/`--target <TARGET>` and/or `-G`/`--gpu <GPU>`, `import` automatically resolves target-specialized module variants when present (falling back to the base filename):
- `import "std/gfx/math3d.asm" as m3d` resolves to `std/gfx/math3d_abisysv_x64.asm` under `--target sysv_x64`.
- `import "std/gpu/backend.asm" as gpu` resolves to `std/gpu/backend_gpuamd_rdna2.asm`, `std/gpu/backend_gpuamd_rdna3.asm`, `std/gpu/backend_gpuadreno_a7xx_abiaapcs64.asm`, or `std/gpu/backend_gpuadreno_a7xx_abiwin64_a64.asm` based on `--gpu` and `--target`.

## Additional Documentation

- [std/simd/SPEC.md](simd/SPEC.md) — Freestanding SIMD specification, CPU feature model, and IEEE-754 guarantees
- [docs/json-and-parse.md](../docs/json-and-parse.md) — `std/parse.asm` and `std/json.asm` (RFC 8259)
- [docs/material-and-gltf.md](../docs/material-and-gltf.md) — `std/gfx/material.asm` (`.kmat`), `std/gfx/gltf.asm`, and `std/gfx/image.asm`
- [docs/portable-gpu-shaders.md](../docs/portable-gpu-shaders.md) — `shader ... end`, `std/gpu/shader_ir.asm`, and multi-GPU lowering backends

## Calling & Return Conventions

All callable routines follow the platform native C ABI (**AAPCS64** / **Win64 ARM64** on AArch64, **System V AMD64** / **Microsoft x64** on x86-64) and use one of three canonical return conventions:

| Convention | AArch64 | x86-64 | Semantics |
| :--- | :--- | :--- | :--- |
| **Single value** | `x0` | `rax` | Direct result |
| **Value + success boolean** | `x0, x1` | `rax, rdx` | `ok = 1` on success; `ok = 0` on failure with value explicitly set (usually `0`) |
| **Raw Linux syscall result** | `x0` | `rax` | Preserves raw kernel return value (`>= 0` or `-errno`) |

Every routine documents its convention, inputs, outputs, clobbers (registers + flags), stack usage, memory effects, preconditions, and calls.

## Opt-In SIMD Modules (`std/simd/`)

See [std/simd/SPEC.md](simd/SPEC.md) for the architecture-independent specification of bounds, overlap, ABI aggregate returns, CPU feature independence, and IEEE-754 numerical semantics (NaN, `±Inf`, `±0.0`, subnormals, scaled `l2_norm`, and fused vs non-fused rounding).

Scalar Layer 1 modules (`std/mem.asm`, `std/str.asm`, `std/math.asm`, `std/arena.asm`, `std/fmt.asm`) use integer/GP registers only so they avoid FP/SIMD state. Note that integer-only routines are **not** inherently interrupt-safe — stack usage (`stack_max`/`stack_net`), stateless reentrancy, and register preservation are documented and verified independently of SIMD requirements.

SIMD primitives live in separate Layer 1 freestanding modules under `std/simd/` with explicit CPU feature requirements declared on regions (`requires=...`, reported in `--map` output and checked by `kyogre advise`):
- `region text, requires=asimd` (AArch64) / `region text, requires=sse2` (x86-64) — architectural baseline once FP/SIMD is enabled.
- `region text_avx2, requires=avx2` *(x86-64 only)* — AVX2 without FMA3 (memory routines and non-fused FP routines).
- `region text_avx2_fma, requires=avx2+fma3` *(x86-64 only)* — fused AVX2 + FMA3 kernels (`axpy_fma`, `dot_fma`).

Modules:
- `std/simd/cpu.asm`: `features`, `has_avx2`, `has_fma3`, `has_avx2_fma`, `decode_x86_features` (capability probe only; never auto-dispatches)
- `std/simd/mem.asm`: `copy`, `set`, `zero`, `eq`, `find_byte`, `count_byte`, `xor_buf` (+ `*_avx2`, requiring only `avx2`)
- `std/simd/f16.asm`: exact IEEE-754 binary16 (`f16`) <-> binary32 (`f32`) slice conversions (`to_f32`, `from_f32`; NEON `fcvtl`/`fcvtn` under `requires=asimd` on AArch64, baseline SSE2 4-wide + exact RNE tail under `requires=sse2` on x86-64; pure GP scalar/slice fallback lives in `std/math_f16.asm`)
- `std/simd/f32.asm`: non-fused `add`, `sub`, `mul`, `scale`, `axpy`, `dot`, `sum`, `min`, `max`, scaled `l2_norm` (+ `*_avx2`), and fused `axpy_fma`, `dot_fma`
- `std/simd/f64.asm`: non-fused `add`, `sub`, `mul`, `scale`, `axpy`, `dot`, `sum`, scaled `l2_norm` (+ `*_avx2`), and fused `axpy_fma`, `dot_fma`
- `std/simd/gemm.asm`: freestanding SIMD matrix/vector kernels (`matmul_f32`, `matmul_acc_f32`, `matvec_f32`, `matvec_q8`; NEON under `requires=asimd`, SSE2 under `requires=sse2`)

## Data Structures (`std/ds/`)

Portable dual-arch (`aapcs64`, `sysv_x64`) Layer 1 freestanding data structures with explicit caller-owned storage and 0 bytes emitted on import:
- `std/ds/hashmap.asm`: open-addressing `u64 -> u64` hash table (`HashMap`, `HmEntry`) with linear probing, tombstones, and FNV-1a/mix hashing (`init`, `get`, `put`, `remove`, `hash_u64`, `hash_bytes`).
- `std/ds/bytebuf.asm`: growable byte buffer (`ByteBuf`) with memmove-safe `push_bytes`, unaligned little/big-endian integer writers (`push_u8`, `push_u16_{le,be}`, `push_u32_{le,be}`, `push_u64_{le,be}`), sticky error tracking, and an optional Linux `mremap` region (`region linux`: `init_mmap`, `ensure_capacity_mmap`, `push_bytes_mmap`, `destroy_mmap`).
- `std/ds/interner.asm`: arena-backed string interner (`StringInterner`, `InternEntry`) using a caller-owned scratch buffer, FNV-1a hashing, embedded-NUL-safe spans, trailing NUL termination, and stable `u32` IDs (`init`, `lookup`, `put`, `get`, `count`, `bytes_used`).
- `std/ds/spsc.asm`: cache-line-separated, arbitrary-stride acquire/release SPSC ring buffer (`SpscRing`, depends on `std/atomic.asm`) with monotonic 32-bit wraparound indices (`init`, `push`, `pop`, `len`, `capacity`, `is_empty`, `is_full`).
- `std/ds/seqlock.asm`: cache-line-isolated seqlock (`Seqlock`, depends on `std/atomic.asm`) with strict AArch64 (`dmb ish` / `dmb ishld` / `stlr` / `ldar`) and x86-64 barriers (`init`, `write_begin`, `write_end`, `read_begin`, `read_retry`, `write_copy`, `read_copy`).

## Unified Cross-OS Façades & Executable Header Templates

- **Cross-OS façades**: `std/os/{fs,net,proc,sync,thread,window}.asm` and `std/crypto/random.asm` dispatch at assembly time via `if_abi` to the active target's OS backend (`linux`, `darwin`, `win32`) with zero runtime overhead.
- **Executable header templates**: `std/elf64_exe.asm` (`wx`, `wx_data`, `wx3`), `std/macho64_exe.asm` (`hdr_minimal`, `hdr_libsystem`, `hdr_metal`, `hdr_metal_cocoa`), and `std/pe64_exe.asm` emit linker-free strict W^X executable headers via parameterized `region` templates.

Verification & test suites:
- Core `std/`: `make test-std` (`tests/test_std.sh`)
- Unicode & XKB (`std/unicode.asm`, `std/os/xkb.asm`): `bash tests/test_std_unicode_xkb.sh`
- Data structures (`std/ds/`): `bash tests/test_std_ds.sh`
- Crypto & networking (`std/crypto/`, `std/net/`, `std/os/net_linux.asm`, dual-arch `std/json.asm`): `bash tests/test_crypto_net.sh`
- SIMD (`std/simd/`): `make test-simd` (`tests/test_simd.sh`, `tests/test_std_simd.sh`, `tests/test_std_simd_x64.sh` — runs natively on `aarch64` and `x86_64` hosts, or under `qemu-x86_64` on non-`x86_64` hosts)
- Graphics & GPU (`std/gfx/`, `std/gpu/`): `make test-gfx` (`tests/test_gfx.sh`) and `make test-gpu` (`tests/test_gpu.sh`)
- Native PE32+ & Win32 (`std/pe64.asm`, `std/pe64_exe.asm`, `std/os/{win32_io,win32_bufio,win32_fs,win32_proc,sync_win32,net_win32,win32_window}.asm`, `std/crypto/random_win32.asm`): `tests/test_std_win32_{pe,io,fs_proc,sync_net,window}.sh` (all static/contract/PE-oracle checks run everywhere; live `win64_a64` & `win64_x64` `.exe`/`.dll` tests execute automatically under WSL2 interop)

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
