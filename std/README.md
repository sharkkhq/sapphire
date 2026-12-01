# Kyogre Freestanding Standard Library (`std/`)

`std/` is a strictly optional collection of zero-cost, bare-metal assembly capabilities for **AArch64** and **x86-64**.

## Core Principles

- **Strictly optional**: zero mandatory startup code, zero runtime, zero implicit mutable state, zero mandatory allocator, zero implicit OS dependencies, zero automatic binary placement, zero mandatory symbols.
- **Explicit layout via `import` / `region` / `emit`**: importing a `std/` module advances `$` by **0 bytes**. Code and data are emitted only where the program explicitly writes `emit <mod>.<region>`.
- **Lexical per-module aliases**: `import "path" as alias` binds `alias` only within the importing file. Independent modules may reuse the same alias for different targets, or import the same module under different aliases; de-duplication by canonical path ensures each module is loaded once.
- **Deterministic resolution**: pass `-I <path-to-repo>` (or `-I std`). Resolution checks file-relative paths first, then supplied `-I` directories in order — no hidden system paths or environment variables.
- **Single portable import path**: consumers write identical `import` lines and symbol names across AArch64 and x86-64; each architecture uses its own native instruction idioms internally.

## Layer Hierarchy

| Layer | Responsibility | Allowed Dependencies | Modules |
| :--- | :--- | :--- | :--- |
| **Layer 0** | ABI definitions, constants, structs, arch primitives (0 bytes emitted) | None | `std/abi/{elf64,linux,pe64,win32,drm,dxg}.asm`, `std/arch/{aarch64,x86_64}.asm`, `std/types.asm`, `std/gfx/{dxgi,d3d12,vulkan,spirv}.asm`, `std/gpu/adreno/{pm4_regs,a7xx_cs_regs}.asm` |
| **Layer 1** | Genuinely freestanding routines and deterministic binary templates | Layer 0 | `std/mem.asm`, `std/str.asm`, `std/math.asm`, `std/arena.asm`, `std/fmt.asm`, `std/cli.asm`, `std/pe64_exe.asm`, `std/gfx/{ppm,spirv_emit,vk_rt,d3d12_rt}.asm`, `std/gpu/shader_ir.asm`, `std/gpu/adreno/{pm4,ir3,compute}.asm` |
| **Layer 1 (SIMD)** | Freestanding SIMD routines (requires FP/SIMD unit enabled; explicit CPU feature regions) | Layer 0 | `std/simd/{cpu,mem,f32,f64}.asm`, `std/gfx/{math3d,mesh}.asm` |
| **Layer 2** | OS interfaces, syscalls, virtual memory, I/O, windowing, hardware GPU runtimes | Layers 0–1 | `std/os/linux.asm`, `std/os/{win32_io,win32_window}.asm`, `std/gfx/{d3d12_win32,vk_win32}.asm`, `std/gpu/dxg/rt.asm` |

## Calling & Return Conventions

All callable routines follow the platform native C ABI (**AAPCS64** on AArch64, **System V AMD64** on x86-64) and use one of three canonical return conventions:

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
- `std/simd/f32.asm`: non-fused `add`, `sub`, `mul`, `scale`, `axpy`, `dot`, `sum`, `min`, `max`, scaled `l2_norm` (+ `*_avx2`), and fused `axpy_fma`, `dot_fma`
- `std/simd/f64.asm`: non-fused `add`, `sub`, `mul`, `scale`, `axpy`, `dot`, `sum`, scaled `l2_norm` (+ `*_avx2`), and fused `axpy_fma`, `dot_fma`

Verification status: AArch64 `std/simd/` is verified natively (`tests/test_std_simd.sh`); x86-64 `std/simd/` is verified statically (oracle, contracts, feature hygiene, ELF64 `.o`/`.so` linking) with native execution pending on an `x86_64` host (`tests/test_std_simd_x64.sh`).

## Example

```asm
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "std/os/linux.asm" as linux

if_arch x86
    bits 64
end
org 0x400000

// ... ELF64 header using elf.ET_EXEC, elf.PT_LOAD, etc. ...

_start:
    // Use mem.copy, linux.write_all, linux.exit ...

emit mem.text
emit linux.text
```
