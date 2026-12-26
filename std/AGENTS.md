# `std/` — Standard Library Agent Guide

Inherits root `AGENTS.md` (style, ergonomics, 0-byte import, pin-safety). Rules below govern all `std/` modules.

## Discovery & Manifest Gate
- Discover existing modules & exact APIs with `./sapphire api --search <sym>` (~2 ms via Merkle-verified `std/api.kidx`, ~1 ms warm in `sapphire serve`), `./sapphire api [--filter <q>]`, and `./sapphire api std/<mod>.asm [--json]`; scaffold new modules/structs/routines via `./sapphire scaffold <module|struct|routine|contract> ...`.
- Declare top-level `module_version M, m, p` outside any `region` in every `std/*.asm` file.
- **Hydro stdlib co-location & freshness:** Every Hydro-authored stdlib module MUST be co-located as `std/<domain>/<name>.hydro` alongside its compiled `std/<domain>/<name>.asm` (zero external `tools/` `.hydro` sources). After editing any `std/**/*.hydro` or Hydro codegen, run `make sync-hydro-std` (topological `--reproducible` recompile with no comment-only churn + manifest refresh); CI enforces `make check-hydro-std` (verifying 1:1 co-location and all primary + transitive `@hydro-input` BLAKE3 digests).
- After adding, removing, or editing any `std/` module, regenerate `std/manifest.toml`, `std/manifest.kidx`, and `std/api.kidx` via `./sapphire std-manifest --write` (CI enforces `./sapphire std-manifest --check`).

## Layer Architecture (3 Layers)
- **Layer 0** (`abi/`, `arch/{aarch64,x86_64}.asm`, `types.asm`, `toml/types.asm`, `json/types.asm`, `gpu/{spirv_spec,types}.asm`, `gpu/rhi/device.asm`, `gpu/*/*_regs.asm`, `hw/ahci.asm`, `audio/types.asm`, `image/types.asm`, `bifrost/types.asm`, `regex/types.asm`): 0-byte constants, structs, and wire layouts only.
- **Layer 1 (Freestanding)** (root core/fmt/parse/json/toml/scan/mem_simd, `toml/{events,doc,simd}.asm`, `json/{parse,output,simd}.asm`, `unicode/{case,norm,props}.asm` + `props_data.inc`, `alloc/{arena,seg}.asm`, `arch/{cpu,dispatch}.asm`, `math/`, `ds/`, `enc/`, `exe/`, `hash/`, `compress/`, `audio/`, `crypto/` non-random, `net/` sans-IO, `image/`, `draw2d/`, `vex/`, `font/`, `scene/`, `video/`, `tui/{ansi,term,vt}`, `hw/`, `usb/`, `display/`, `gpu/{mem,shader_ir,spirv*,dxil,vk/rt,d3d12/rt,rhi/backend_headless}` & vendor L1 lowerers): zero OS imports, zero `sys_trap`/syscalls, zero hidden allocation. Opt-in SIMD regions declare explicit `requires=<feat>[+<feat>...]` attributes per `docs/simd-spec.md`; scalar regions stay GP-only (`--no-simd`).
- **Layer 2** (`os/`, `io.asm`, `host_exe.asm`, `alloc/slab.asm` optional `vm`, `crypto/random*.asm`, `net/https.asm`, `storage/{wal,kkv}.asm`, `tui/term_linux.asm`, `gpu/{backend*,drm/*,dxg/*,swapchain,vk/linux,vk/win32,d3d12/win32,rhi/facade,rhi/backend_{d3d12,metal,ruby,vk13}}`, `bifrost/{auto,static,window_present,drivers/*}`): OS/GPU runtimes. Prefer the root `AGENTS.md` zero-byte `alias` cross-OS facades.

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
- **Zero-harness standalone proof (preferred):** `./sapphire check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt [--only <sym>] [--json] <file.asm>` (`0 findings`; use `advise --fix-contracts --diff` to preview safe volatile/stack contract updates).
- **Parameterized regions:** If a module uses parameterized regions, prove `contract` bodies on a harness declaring `pin rt @ sysv_x64:r15, aapcs64:x28` and `emit`ing the module's regions.
- **Dual-arch tests:** Add `tests/test_std_<name>.sh` sourcing `tests/test_common.sh` (`run_x64` / `run_a64`) covering 0-byte import, pin-safe contract proofs, runtime vectors, and negative bounds; register it in `tools/run_suites.py` (note: `make test-std` runs only `tests/test_std.sh`). Also run `make test-gpu` / `make test-gfx` when relevant.
