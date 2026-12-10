# Sapphire — Agent & Contributor Guide

**Abstract notation, never machine behavior.**
Every emitted byte, register write, stack frame, and CPU/GPU instruction in Sapphire is explicit, deterministic, and statically verifiable.

---

## Core Aesthetics & Coding Ethos

1. **Plain English, minimal, and correct.** Name modules, functions, structs, and fields for what they mean in plain English. Avoid cryptic C-isms (`sz`, `cnt`, `ptr`, `ctx`, `buf`, `del`, `cap`, `foo_t`, `NULL`) and avoid POSIX/UNIX/GNU cruft (`pread64`, `wcwidth`, `strcasecmp`, `getopt`, `creat`, `errno` macros) in public APIs.
2. **Never prefix symbols with their module name.** Sapphire imports always namespace symbols (`import "std/ds/hashmap.asm" as map`). Write `map.get`, `map.put`, `map.remove`, `sha256.init`, `qoi.encode_rgba8`, `http.parse_request` — never `map.hm_get` or `sha256.sha256_init`.
3. **Single-tab indentation.** Use one literal tab (`\t`) per nesting level in `.asm` and `.hydro` files. Do not pad code with multi-space indentation or ASCII-art columns.
4. **Use Sapphire's ergonomics by default:**
	- Write portable `do ... end` with `abi.*` roles (`abi.arg0..arg5`, `abi.ret0..ret1`, `abi.t0..t1`, `abi.s0..s4`, `abi.lr`, `abi.volatile_gp`, `abi.syscall_clobbers`) rather than duplicating `if_arch x86 ... elseif_arch aarch64 ... end`.
	- Use `frame save ... locals(...) align 16`, `match` / `when`, `struct Name, layout=c`, `enum`, zero-byte `alias`, `:=` elided copies, `sext*`/`zext*`, `addr.near`, `addr_stack`, `invoke`/`tail_invoke`/`invoke_ind`, `sys_trap` directly inside portable `do`, and `dll_import` for Win32 PE32+ imports.
	- Use `std/elf64_exe.asm`, `std/macho64_exe.asm`, and `std/pe64_exe.asm` instead of hand-rolling executable headers.
	- Rely on `std/` auto-resolution and `sapphire.toml` `[packages]` — do not pass `-I .` or write fragile `../../` relative imports.
	- Root files already default to 64-bit mode — do not write `if_arch x86 / bits 64 / end` boilerplate.
5. **Pin-safety across `std/`.** Never clobber `abi.s5` (`r15` on `sysv_x64`) or `x28` (on `aapcs64`) inside `std/` modules. Every `std/` module must pass `sapphire check --target sysv_x64,aapcs64 --contracts` cleanly under `pin rt @ sysv_x64:r15, aapcs64:x28` with 0 errors and 0 findings.
6. **Zero bytes on import.** Every `std/` module must emit 0 bytes when imported; code and data belong in explicit `region` blocks placed only where callers write `emit`.
7. **Reuse `std/` — never reinvent it.** Before writing a helper (hashing, LZ4/DEFLATE/Zstd, CRC32C, JSON, TOML, UTF-8, XKB, TTF, QOI, PNG, 2D blitting, `f64` math, TUI, OS syscalls), check `std/` first.

---

## Repository Map

| Path | What lives here |
| --- | --- |
| `src/` | Self-hosted portable-assembly toolchain (`./sapphire`): assembler, disassembler, ELF64/EXE writers, GPU shader compiler, `advise`/`check` contract engine |
| `bootstrap/` | C17 Stage-0 seed **git submodule** (`sharkkhq/sapphire-c17`). Any language/syntax change in `src/` that `bootstrap` must assemble needs matching C17 parity committed & pushed in `bootstrap/` first, then submodule bump in `sapphire`. |
| `std/` | Freestanding & OS standard library (Layer 0 ABI/types, Layer 1 freestanding, Layer 1 SIMD, Layer 2 OS/GPU/windowing) |
| `tools/hydro/` | Pure-assembly Hydro compiler (`./hydro`, portable `sysv_x64` & `aapcs64`) |
| `tools/defogger/` | Pure-assembly CPU/GPU debugger, tracer & time-travel replay tool (`./defogger`, imported via `import "defogger/..."`) |
| `tools/sapphire_fuzz/` | Dual-arch native fuzzer (`./sapphire_fuzz`, portable `sysv_x64` & `aapcs64`) |
| `tools/gpu-specgen/` | Go generator for Defogger KHD binary GPU register tables (enforced by `diff -u` in `test_khd.sh` & `test_gpuperf.sh`) |
| `examples/` | Bare-metal showcases: cross-GPU compute (`compute_ppm`, `sgemm_atomic`, `raytrace_3d`), Aquarium, HTTP/TLS/crypto, Vulkan/D3D12 |
| `tests/` | Parallel tiered test suites (`tools/run_suites.py`), ISA oracles, self-host fixed-point, difftests, Hydro, Defogger, GPU/GFX |
| `docs/` | Specifications for language, portable `do`, ABI profiles, contracts, GPU shaders, Hydro, Defogger |
| `sapphire.toml` | Workspace `[packages]` manifest (`defogger`, `hydro`, `fuzz`, `aquarium`) |

---

## Build & Verification Cheat Sheet

```bash
make                        # Bootstrap & verify byte-identical ./sapphire (s1 == s2)
make bootstrap              # Rebuild C17 seed in bootstrap/
make hydro                  # Build ./hydro
make defogger               # Build ./defogger
make sapphire_fuzz && make fuzz  # Build & run native $(HOST_ABI) fuzzer
make aquarium               # Build Aquarium GPU showcase

make check                  # Fast parallel verification gate (~45s, 79 suites)
make test-selfhost          # Stage 0 -> 1 -> 2 -> 3 byte-identical fixed point (x64 & a64)
make test-std               # Core std/ dual-arch parity & runtime tests
make test-gpu               # GPU shaders, AMD RDNA2/3, Adreno, Wayland/X11 & Aquarium
make test-gfx               # 2D/3D GFX, QOI/PNG/TTF/glTF, Vulkan/D3D12
make test-hydro             # Hydro dual-ABI contract proofs & E2E tests
SAPPHIRE=./sapphire bash tests/defogger/test_advise_gate.sh  # All 37 Defogger contract gates
```

**Contract gate rule:** Always verify modified `.asm` with `./sapphire check --target sysv_x64,aapcs64 --contracts <file.asm>` (expect **0 violated, 0 unproven, 0 findings**). When working on `src/` in parallel with other tasks, build into `/tmp/opencode/` rather than overwriting `./sapphire`.

---

## Project Skills (`.opencode/skills/`)

Load the relevant skill before non-trivial work in its domain:

- **`sapphire-style`** — Complete coding style guide: single-tab formatting, plain-English naming, no C-isms or POSIX/GNU cruft, full Sapphire ergonomics, reserved keywords & pitfalls.
- **`sapphire-stdlib`** — Complete `std/` module map (Layers 0–2), unified cross-OS façades, authoring rules, pin-safety, `// hydro:` FFI annotations, and dual-arch test templates.
- **`sapphire-compiler`** — Self-hosting `src/` + `bootstrap/` submodule workflow, table-driven encoder/disassembler patterns, ISA oracle sweeps, and difftest rules.
- **`sapphire-gpu-hydro-defogger`** — Portable GPU shaders & unified `std/gpu/backend.asm`, Hydro compiler & codegen conventions, Defogger modular architecture & live GPU kernel-hazard rules.
