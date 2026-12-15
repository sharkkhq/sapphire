# `std/` — Standard Library Agent Guide

Inherits root `AGENTS.md` (style, ergonomics, 0-byte import, pin-safety). Rules below govern all `std/` modules.

## Discovery & Manifest Gate
- Discover existing modules & exact APIs with `./sapphire api [--filter <q>]` and `./sapphire api std/<mod>.asm [--json]` (backed by `std/manifest.toml`); never guess paths or reinvent existing codecs, crypto, or OS helpers.
- Declare top-level `module_version M, m, p` outside any `region` in every `std/*.asm` file.
- After adding, removing, or editing any `std/` module, regenerate `std/manifest.toml` and `std/manifest.kidx` via `./sapphire std-manifest --write` (CI enforces `./sapphire std-manifest --check`).

## Layer Architecture
- **Layer 0** (`abi/`, `arch/`, `types.asm`, `gfx/{dxgi,d3d12,vulkan,spirv}.asm`, `gpu/*/*_regs.asm`, `hw/ahci.asm`): 0-byte constants, structs, and wire layouts only.
- **Layer 1 (Freestanding)** (root core/fmt/parse/json/toml/math, `ds/`, `enc/`, `hash/`, `compress/`, `audio/`, `crypto/` non-random, `net/` sans-IO, `gfx/` scalar, `tui/{ansi,term,vt}`, `hw/`, `usb/`, `display/`, `gpu/{mem,shader_ir,spirv}` & vendor L1 lowerers): zero OS imports, zero `sys_trap`/syscalls, zero hidden allocation.
- **Layer 1 SIMD** (`simd/` + `*_abi*.asm` SIMD specializations): opt-in explicit `requires=<feat>[+<feat>...]` CPU-feature regions per `std/simd/SPEC.md`; scalar L1 stays GP-only.
- **Layer 2** (`os/`, `io.asm`, `host_exe.asm`, `crypto/random*.asm`, `net/https.asm`, `storage/{wal,kkv}.asm`, `tui/term_linux.asm`, `gpu/backend*`, `gpu/swapchain.asm`): OS/GPU runtimes. Prefer the root `AGENTS.md` zero-byte `alias` cross-OS facades.

## Module-Authoring Invariants
- **Pin & platform reserves:** In addition to `abi.s5`/`r15`/`x28`, never clobber `x18` on `darwin_a64`/`win64_a64`; spill to `frame locals(...)`.
- **6-ABI & suffix resolution:** Target suffixes (`_abi<target>`, `_gpu<target>`) resolve automatically. Prefer `<= 4`-arg descriptor structs for `win64_x64` and guard `rdx` across x64 `div`/`mul`.
- **Uniform sibling APIs:**
  - Hashes: `init`, `update`, `finish`, `hash`, `hmac`, `hkdf_*`; AEADs: `seal`, `open`; curves: `pubkey`, `sign`, `verify`, `shared_secret`.
  - Codecs: `decode_header`, `decode`, `encode`; compression: `compress_bound`, `compress`, `decompress`.
  - Collections: `init`, `get`, `put`, `remove`, `len`, `capacity`, `reset`, `ensure_capacity`.
- **Hydro FFI:** Keep `// hydro: function name(arg: type)[: ret]` immediately above every public `contract` (void omits `: ret`; 2-return uses `: (T1, T2)`; pointers use `*T` / `*const T`).

## `std/gpu/` Backend Invariants
- `import "std/gpu/backend.asm" as gpu` is a virtual path resolved by `--gpu` (+ `--target`) to `std/gpu/backend_gpu*.asm`.
- Every selector must expose `core`, `compute`, `text`, and `gfx` regions (empty stubs where unused) and emit its own internal `std/` dependencies (e.g., `mem.text`).
- Portable shaders lower via `std/gpu/shader_ir.asm` into vendor lowerers and `std/gpu/spirv.asm`.

## Verification
- **Lint/format on raw module:** `./sapphire check --target sysv_x64,aapcs64 --pin-safe --lint --fmt [--json] <file.asm>` (`0 findings`).
- **Contract proofs (important):** Because `std/*.asm` emits 0 bytes on import, validate standalone modules with `--check-unemitted` (`./sapphire check --target sysv_x64,aapcs64 --check-unemitted --failures-only <file.asm>`) or a harness that declares `pin rt @ sysv_x64:r15, aapcs64:x28` and `emit`s the module's regions.
- **Dual-arch tests:** Add `tests/test_std_<name>.sh` sourcing `tests/test_common.sh` (`run_x64` / `run_a64`) covering 0-byte import, pin-safe contract proofs, runtime vectors, and negative bounds; register it in `tools/run_suites.py` (note: `make test-std` runs only `tests/test_std.sh`). Also run `make test-gpu` / `make test-gfx` when relevant.
