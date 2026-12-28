# Sapphire — Agent Guide

**Abstract notation, never machine behavior.** Every emitted byte, register write, stack frame, and CPU/GPU instruction is explicit, deterministic, and statically verifiable.

## Prime Directive: Self-Hardening Verification (Audits & Adversarial Review)
Treat every defect discovered during code review, auditing, debugging, or adversarial review as **research into the verification infrastructure itself** — not just a one-off bug to patch. For every finding, explicitly ask and answer three questions:
1. **Could Sapphire (`check` / `advise` / `fix`) have statically rejected this?** (contracts, alias-clobber, bounds/layout, ABI, pin-safety, lint)
2. **Could VAPOR have automatically exposed this?** (fuzzing, differential/model checking, property/shadow verification)
3. **Could Defogger have detected this in the emitted binary?** (provenance, KTR time-travel traces, Kscript assertions, register/memory/shader checks)

Whenever a defect class is generalizable, close the tooling gap (or file a focused follow-up) alongside fixing the bug so future reviews rely progressively less on manual guesswork and more on mechanical proof.

## Style & Naming
- **Plain English, prefix-free exports:** `import "path" as mod` namespaces symbols — write `map.get`, `sha256.init`, `unicode.display_width`, never `map.hm_get` or `sha256.sha256_init`.
- **No C-isms or POSIX/GNU cruft:** Avoid `sz`/`cnt`/`ctx`/`buf`/`del`/`cap`/`foo_t`/`NULL` and `wcwidth`/`pread64`/`getopt`/`strcasecmp`. Use `u8..u64`, `i8..i64`, `f32`/`f64`, `usize`/`isize`, `ptr`/`c_long`/`c_ulong`, PascalCase structs, `0`/`1`, leading `_` for private helpers, `(ptr, len)` slices over C strings, and caller-owned storage over global state.
- **Formatting:** Single literal tab (`\t`) per block level in `.asm` and `.hydro`; no ASCII-art column padding. Auto-format with `./sapphire fix --fmt-only --write <file.asm>`.

## Sapphire Ergonomics
- **Portable `do ... end` by default** across all 6 ABI profiles (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`): use `abi.arg0..arg5`, `abi.ret0..ret1`, `abi.t0..t1`, `abi.s0..s4`, `abi.lr`, `abi.volatile_gp`, `abi.syscall_clobbers`, `:=` elided copies, `sext*`/`zext*`, `addr.near`, `addr_stack`, `invoke`/`tail_invoke`/`invoke_ind`, and bare `sys_trap` directly inside portable `do`. Reserve `if_arch`/`if_abi` for genuine ISA intrinsics.
- **Zero-overhead constructs:** `frame save ... locals(...) align 16`, `match`/`when` (immediates `0..4095` only), `struct Name, layout=c` + `assert Name.SIZE == ...`, `enum`, zero-byte `alias`, `dll_import` (Win32 PE32+), and `std/{elf64,macho64,pe64,host}_exe.asm` instead of hand-rolled executable headers.
- **Imports & defaults:** Root files default to 64-bit mode (omit `if_arch x86 / bits 64 / end`). Rely on `std/` auto-resolution and `sapphire.toml` (`[packages]`, `[project]`, `[check]`, `[tools]`, `[defogger]`, `[bin.<name>]`) — never pass `-I .` or write fragile `../../` imports.

## High-Leverage Pitfalls
- **Reserved keywords & register names:** Never use directives/keywords (`reserve`, `fill`, `emit`, `str`, `f32`, `f64`, `push`, `pop`, `frame`, `pin`, `match`, `when`, `goto`, `continue`, `break`, `stack`) or **any x86/AArch64 register name** (`fs`, `ds`, `cs`, `es`, `gs`, `ss`, `b3`/`b0..b31`, `s0..s31`, `d0..d31`, `q0..q31`, `x11`, `ch`, `al`, `sp`, `lr`, `v0`) as labels, `let` bindings, or module aliases (e.g. `as osfs`, `as blake3`, `as x11c`, `as fb`).
- **ABI register overlaps & limits:** On `aapcs64`, `abi.arg0`/`abi.ret0` share `x0` (`arg1`/`ret1` share `x1`) — save or `assert_distinct` before writing `ret0`. On `win64_x64`, only 4 GP arg regs exist (`abi.arg0..arg3`).
- **Pin-safety & 0-byte import:** Reusable libraries must emit 0 bytes on import (explicit `region` + caller `emit`) and never touch `abi.s5`, `r15` (`sysv_x64`/`darwin_x64`/`win64_x64`), or `x28` (AArch64).

## Consumer Rules (`std/`, GPU, Hydro)
- Import canonical `.hydro` directly. Handwritten `.asm` remains supported; do not generate or track assembly companions.
- **Reuse `std/` first:** Discover modules & exact APIs with `./sapphire api --search <sym>` (~2 ms via Merkle-verified `std/api.kidx`, ~1 ms warm in `sapphire serve`), `./sapphire api [--filter <q>]`, and `./sapphire api std/<mod>.asm [--json]` before reading full `.asm` files. Prefer unified cross-OS facades (`std/os/{audio,fs,io,net,poll,proc,sync,thread,time,vm,watch,window}.asm`, `std/crypto/random.asm`, `std/host_exe.asm`) and `std/abi/exe.asm` + `std/exe/{exe,loader,signer}.asm` for EXE1.
- **Portable GPU shaders:** Declare `shader compute|vertex|fragment <name> ... end` (0 bytes), lower via `emit <name> as gpu.target`, and `import "std/gpu/backend.asm" as gpu` (`emit gpu.{core,compute,text,gfx}` across AMD RDNA2/3, Adreno A7xx, Apple MSL, Intel Gen9/Gen12/Xe/Xe2, NVIDIA SM30–SM80, SPIR-V). Use `<lbl>.*` and `gpu.*` metadata constants.
- **Hydro (`.hydro`):** Read `tools/hydro/AGENTS.md` before writing `.hydro` — ignore older "unimplemented" banners in `docs/hydro-*.md`; `pin`, SIMD vectors, `shader vertex`/`fragment`, `texture`, `defer`, `union`, and typed fn pointers are implemented in `./hydro`.

## Repository Map
- `src/` — Self-hosted toolchain (`./sapphire`): 9 core verbs (`build`, `check`, `fix`, `test`, `inspect`, `new`, `exe`, `serve`, `version`), `sapphire.toml` v2, `--profile fast|strict|stdlib`, `--prove`, GPU shaders, and full legacy aliases (`--help-all`).
- `bootstrap/` — Self-hosted golden Stage-0 binaries (`sapphire-{sysv_x64,aapcs64,darwin_a64}` + `SHA256SUMS`, zero external submodules, zero C toolchain; promote via `make update-bootstrap`).
- `std/` — 3-layer (`L0`/`L1`/`L2`) freestanding and OS/GPU standard library (`abi/`, `alloc/`, `arch/`, `audio/`, `bifrost/`, `compress/`, `crypto/`, `display/`, `draw2d/`, `ds/`, `enc/`, `exe/`, `font/`, `gpu/`, `hash/`, `hw/`, `image/`, `ir/`, `math/`, `net/`, `os/`, `parse/`, `regex/`, `scene/`, `storage/`, `time/`, `tui/`, `usb/`, `vex/`, `video/`); live index in `std/manifest.toml`.
- `tools/hydro/` — Pure-assembly Hydro compiler (`./hydro`, package `hydro`).
- `tools/defogger/` & `tools/gpu-specgen/` — Unified 6-ABI portable CPU/GPU analyzer, decompiler, KTR correlator, transactional rewriter, Unown/Sapphire remediator, TUI & 30-tool MCP (`./defogger`, package `defogger`), in-process Linux x86-64 `ptrace`/KFD/`rr` and Milotic GUI (`./defogger gui`), Windows PE (`make defogger DEFOGGER_ABI=win64_x64`), and KHD register table generator.
- `skills/` — Token-cheap portable agent skills (`sapphire`, `hydro`, `defogger`; synced to `sharkkhq/sapphire-skills`).
- `tools/sapphire_fuzz/`, `examples/`, `tests/`, `docs/`, `sapphire.toml` — Native fuzzer (`fuzz`), showcases (`aquarium`), tiered test runner (`tools/run_suites.py`), specs, workspace packages.

## Build & Verification
```bash
make                                                                  # Golden Stage-0 -> Stage-1 == Stage-2 fixed-point bootstrap (zero C compiler)
make update-bootstrap                                                 # Cross-build, verify & promote bootstrap/sapphire-{sysv_x64,aapcs64,darwin_a64} + SHA256SUMS
./sapphire build [bin_name|file.asm|file.hydro] [-t <abi>] [--no-cache] [-j N] [-o <out>] # Assemble/build binary or [bin.<name>] from sapphire.toml
./sapphire run [bin_name|file.asm|file.hydro] [-- args...]            # Build and run host binary directly
./sapphire fmt [file.asm|...]                                         # Format sources (routes through fix --fmt-only)
./sapphire inspect api [file.asm|file.hydro] [--filter <q>] [--search <sym>] [--json] # Search std/ or inspect .asm/.hydro APIs directly
./sapphire inspect <plan|cost|abi|ident|symbol|state|scope|disasm> [args...] # Query resolved build plan, post-layout costs, 6-ABI maps, or disasm
./sapphire new <project|routine|struct|module|contract> [args...]     # Scaffold a new project, single-tab boilerplate, or portable contract
./sapphire check [--profile fast|strict|stdlib|verified] [--prove] [--trans-val] [--only <sym>] [--json] <file.asm|-> # Contracts, lint, fmt, SMT proofs & translation validation
./sapphire fix [--write|--diff|--fmt-only] [--fix-contracts] [--json] <file.asm|-> # Proof-gated transactional repair & formatting
./sapphire exe <sign|verify|inspect|status|update> [args...]          # Verifiable EXE1 package lifecycle
./sapphire serve [--mcp]                                              # Warm stdio MCP / JSON-RPC 2.0 server (7 tools; batch arrays)
./sapphire test [path|dir] [--target <abi,...>] [--json]              # Portable native/QEMU test runner
./defogger <info|disas|decomp|cfg|xrefs|diff|note|sig|trace|patch|doctor [--fix]|eval|type|pm4|perfetto|remote|tui|gui|serve --mcp>
./defogger <live|run <prog>|-e <cmd>|--mcp>                           # In-process Linux x86-64 ptrace/KFD/rr
./sapphire std-manifest --write                                      # Refresh canonical declarations and indexes
make check-hydro-sources                                              # Reject tracked generated assembly and build-directory imports
make check                                                            # Fast parallel verification gate (tools/run_suites.py --tier check)
make check-full                                                       # Full pre-push gate (ISA --full, gpu, gfx, asan, fuzz, defogger)
make test-selfhost                                                    # Domain suites: also test-std, test-gpu, test-gfx, test-hydro, test-defogger
```

## Subtree Guides (Read Before Editing)
- `src/**` or `bootstrap/**` → `src/AGENTS.md`
- `std/**` → `std/AGENTS.md`
- `std/bifrost/**` → `std/bifrost/AGENTS.md`; native backends also read `std/bifrost/drivers/AGENTS.md`.
- `tools/hydro/**` or any `*.hydro` (including `tests/hydro/`) → `tools/hydro/AGENTS.md`
- `tools/defogger/**` or `tools/gpu-specgen/**` → `tools/defogger/AGENTS.md`
