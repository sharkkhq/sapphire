# `std/` — Standard Library Agent Guide

Inherits root `AGENTS.md` (formatting, naming, ergonomics). Rules below govern all `std/` modules.

## Discovery & Manifest Gate
- Discover existing modules in `std/manifest.toml` before writing code; never guess paths or reinvent existing codecs, crypto, or OS helpers.
- Declare top-level `module_version M, m, p` outside any `region` in every `std/*.asm` file.
- After adding, removing, or editing any `std/` module, regenerate `std/manifest.toml` and `std/manifest.kidx` via `./sapphire std-manifest --write` (CI enforces `./sapphire std-manifest --check`).

## Layer Architecture
- **Layer 0** (`abi/`, `arch/`, `types.asm`, `gfx/{dxgi,d3d12,vulkan,spirv}.asm`, `gpu/*/*_regs.asm`, `hw/ahci.asm`): 0-byte constants, structs, and wire layouts only.
- **Layer 1 (Freestanding)** (root core/fmt/parse/json/toml/math, `ds/`, `enc/`, `hash/`, `compress/`, `audio/`, `crypto/` non-random, `net/` sans-IO, `gfx/` scalar, `tui/{ansi,term,vt}`, `hw/`, `usb/`, `display/`, `gpu/{mem,shader_ir,spirv}` & vendor L1 lowerers): zero OS imports, zero `sys_trap`/syscalls, zero hidden allocation.
- **Layer 1 SIMD** (`simd/` + `*_abi*.asm` SIMD specializations): opt-in explicit `requires=<feat>[+<feat>...]` CPU-feature regions per `std/simd/SPEC.md`; scalar L1 stays GP-only.
- **Layer 2** (`os/`, `io.asm`, `host_exe.asm`, `crypto/random*.asm`, `net/https.asm`, `storage/{wal,kkv}.asm`, `tui/term_linux.asm`, `gpu/backend*`, `gpu/swapchain.asm`): OS/GPU runtimes. Prefer zero-byte `alias` cross-OS facades (`std/os/{audio,fs,io,net,poll,proc,sync,thread,time,vm,watch,window}.asm`, `std/crypto/random.asm`, `std/host_exe.asm`).

## Hard Invariants
- **0 bytes on import:** Never emit code or data outside `region`; callers place code explicitly with `emit <mod>.<region>`.
- **Pin-safety:** Never clobber `abi.s5` (`r15` on `sysv_x64`, `x28` on AArch64) or `x18` on `darwin_a64`/`win64_a64`; spill to `frame locals(...)`.
- **6-ABI discipline:** Target suffix auto-resolution (`_abi<target>`, `_gpu<target>`) selects specializations. `win64_x64` has only 4 GP arg regs (`abi.arg0..arg3`) — prefer `<= 4`-arg descriptor structs and guard `rdx` across x64 `div`/`mul`.
- **Uniform sibling APIs:**
  - Hashes: `init`, `update`, `finish`, `hash`, `hmac`, `hkdf_*`; AEADs: `seal`, `open`; curves: `pubkey`, `sign`, `verify`, `shared_secret`.
  - Codecs: `decode_header`, `decode`, `encode`; compression: `compress_bound`, `compress`, `decompress`.
  - Collections: `init`, `get`, `put`, `remove`, `len`, `capacity`, `reset`, `ensure_capacity`.
- **Hydro FFI:** Keep `// hydro: function name(arg: type)[: ret]` immediately above every public `contract` (void omits `: ret`; 2-return uses `: (T1, T2)`; pointers use `*T` / `*const T`).

## `std/gpu/` Unified Backend & Shaders
- `import "std/gpu/backend.asm" as gpu` is a virtual import resolved by `--gpu` (+ `--target`) to `std/gpu/backend_gpu*.asm` across AMD RDNA2/3, Adreno A7xx, Apple MSL, Intel Gen9/Gen12/Xe/Xe2, and NVIDIA SM30–SM80.
- Every selector must expose `core`, `compute`, `text`, and `gfx` regions (empty stubs where unused) and emit its own internal `std/` dependencies (e.g., `mem.text`).
- Portable shaders lower via `std/gpu/shader_ir.asm` into vendor lowerers and `std/gpu/spirv.asm`; use `<lbl>.*` and `gpu.*` metadata constants instead of magic numbers.

## Verification
- Run `./sapphire check --target sysv_x64,aapcs64 --contracts --pin-safe --lint --fmt <file.asm>` — require `0 violated, 0 unproven, 0 findings`.
- Add a dual-arch test `tests/test_std_<name>.sh` sourcing `tests/test_common.sh` (`run_x64` / `run_a64`) covering 0-byte import, pin-safe contracts, runtime vectors, and negative bounds; register it in `tools/run_suites.py`.
- Run relevant suites: `make test-std`, `make test-gpu`, `make test-gfx`.
