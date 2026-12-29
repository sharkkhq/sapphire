# `std/` — Standard Library Guide

Inherits root `AGENTS.md` (style, 0-byte import, pin-safety, Hydro rules). Local rules for `std/`.

## Manifest & Scaffolding
- Declare top-level `module_version M, m, p` outside any `region` in every `std/*.asm`.
- Scaffold with `./sapphire new <module|struct|routine|contract> ...`; query with `./sapphire inspect api --search <sym>`.
- After any `std/` add/edit/remove, run `./sapphire std-manifest --write` (CI enforces `--check`) and `make check-hydro-sources`.

## 3-Layer Architecture
- **L0 (0-byte types/wire layouts):** `abi/`, `arch/{aarch64,x86_64}.asm`, `types.asm`, `*/types.asm`, `gpu/{spirv_spec,rhi/device}.asm`, `gpu/*/*_regs.asm`, `hw/ahci.asm`.
- **L1 (Freestanding):** Zero OS imports, zero `sys_trap`, zero hidden allocation. Root core/fmt/parse/json/toml/scan/mem_simd, `alloc/{arena,seg}.hydro`, `arch/cpu.asm`, `arch/dispatch.hydro`, `math/`, `ds/`, `enc/`, `exe/`, `hash/`, `compress/`, `audio/`, `crypto/` (non-random), `net/` (sans-IO), `image/`, `vex/`, `font/`, `scene/`, `video/`, `tui/{ansi,term,vt}`, `hw/`, `usb/`, `display/`, `gpu/{mem,shader_ir,spirv*,dxil,vk/rt,d3d12/rt,rhi/backend_headless}` & vendor L1 lowerers. Opt-in SIMD regions declare `requires=<feat>[+<feat>...]` (`docs/simd-spec.md`); scalar regions stay GP-only (`--no-simd`). Note: `std/draw2d/` is deprecated and migrating to `std/bifrost/` (`docs/draw2d-to-bifrost-migration.md`).
- **L2 (OS/GPU runtimes):** `os/`, `io.asm`, `host_exe.asm`, `alloc/slab.asm`, `crypto/random*.asm`, `net/https.asm`, `storage/{wal,kkv}.asm`, `tui/term_linux.asm`, `gpu/{backend*,drm/*,dxg/*,swapchain,vk/{linux,win32},d3d12/win32,rhi/{facade,backend_*}}`, `bifrost/{auto,static,window_present,drivers/*}`.

## Module Invariants
- Target suffixes (`_abi<target>`, `_gpu<target>`) resolve automatically. Prefer `<=4`-arg descriptor structs for `win64_x64`; guard `rdx` across x64 `div`/`mul`.
- **Uniform sibling APIs:**
  - Hashes: `init`, `update`, `finish`, `hash`, `hmac`, `hkdf_*`; AEADs: `seal`, `open`; curves: `pubkey`, `sign`, `verify`, `shared_secret`.
  - Codecs: `decode_header`, `decode`, `encode`; compression: `compress_bound`, `compress`, `decompress`.
  - Collections: `init`, `get`, `put`, `remove`, `len`, `capacity`, `reset`, `ensure_capacity`.
- **Hydro FFI:** Place `// hydro: function name(arg: type)[: ret]` directly above every public `contract` (void omits `: ret`; 2-return `: (T1, T2)`; `*T`/`*const T`).

## `std/gpu/` Backends
- `import "std/gpu/backend.asm" as gpu` resolves via `--gpu` (+ `--target`) to `std/gpu/backend_gpu*.asm`.
- Every selector exposes `core`, `compute`, `text`, `gfx` regions (empty stubs where unused) and emits its own internal `std/` deps. Portable shaders lower via `std/gpu/shader_ir.hydro` → vendor lowerers / `std/gpu/spirv.hydro`.

## Verification
- **Standalone proof:** `./sapphire check --profile stdlib -t sysv_x64,aapcs64 [--only <sym>] [--json] <file.asm>` (`0 findings`; preview fixes with `./sapphire fix --fix-contracts --diff`).
- **Parameterized regions:** Prove `contract`s via a harness declaring `pin rt @ sysv_x64:r15, aapcs64:x28` and emitting the regions.
- **Dual-arch tests:** Add `tests/test_std_<name>.sh` (`tests/test_common.sh` `run_x64`/`run_a64`: 0-byte import, pin-safe proofs, runtime vectors, negative bounds) and register in `tools/run_suites.py` (`make test-std` runs only `tests/test_std.sh`). Run `make test-gpu` / `make test-gfx` when relevant.
