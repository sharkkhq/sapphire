# `src/` — Self-Hosted Sapphire Compiler

Inherits root `AGENTS.md`. Rules below govern compiler development in `src/`.

## Parallel Build Safety
- Never overwrite `./sapphire` while other builds or tests may run concurrently.
- Stage Stage-0 → Stage-1 → Stage-2 in `/tmp/` using host ABI (`sysv_x64`, `aapcs64`, or `darwin_a64`) and verify byte-identity before promoting:
  `./bootstrap/sapphire build --target ${HOST_ABI:-sysv_x64} src/sapphire.asm -o /tmp/sapphire_s1 && chmod +x /tmp/sapphire_s1 && /tmp/sapphire_s1 build --target ${HOST_ABI:-sysv_x64} src/sapphire.asm -o /tmp/sapphire_s2 && cmp /tmp/sapphire_s1 /tmp/sapphire_s2`
  (on `darwin_a64`, copy `s1` to `s1.run` and `codesign -s - -f -i sapphire /tmp/sapphire_s1.run` before executing so unsigned `s1 == s2` holds).

## Golden Stage-0 Seeds (`bootstrap/`)
- Sapphire is 100% self-hosted with zero external submodules and zero C compiler requirement: `bootstrap/` stores verified SHA-256 golden Stage-0 binaries (`sapphire-{sysv_x64,aapcs64,darwin_a64}` + `SHA256SUMS`).
- Adding new syntax/directives to `src/` follows a clean 2-step promotion: first implement & test the feature in `src/` (built with the current golden), run `make update-bootstrap` to promote the verified Stage-1 == Stage-2 goldens across all 3 host ABIs, and then adopt the new syntax inside `src/` itself.
- Pure internal `src/` refactors that do not adopt new syntax in `src/` do not need to bump `bootstrap/` goldens.

## Subsystem Map
- **Driver/OS/CLI:** `state.asm` (0-byte single source of truth for `State`, `ST_*`, constants & structs), `sys_common.asm` (shared portable runtime helpers), `sapphire.asm`, `sapphire_exe.asm`, `spine.asm`, `cli.asm`, `api.asm`, `query.asm`, `scaffold.asm`, `serve.asm`, `test_runner.asm`, `sys.asm` (Linux/Darwin primitives only), `os_ruby.asm` (Ruby capability primitives only), `toml.asm`.
- **Frontend/ABI/portable:** `lexer.asm`, `expr.asm`, `ieee.hydro`, `core*.asm`, `ext.asm`, `frames.asm`.
- **ISA codecs:** `x86_*.asm`, `a64_*.asm` — prefer table-driven `lookup_tbl`/`lookup_tbl_ci` and shared encode/decode `rev_lookup_tbl` over `if`/string ladders.
- **Shaders:** `shader.asm` → `std/gpu/{shader_ir,adreno/ir3,amd/rdna,apple/msl,intel/eu,nvidia/sass*,spirv}.asm`.
- **Outputs/provenance:** `elf64_obj.asm` (`--emit obj`), `exe*.asm` (`--emit exe`/`exe-lib`), `macho_sign.asm` (`--sign-macho`), `debug_info.asm` (`--defogger`).
- **Advisor/prover/repair:** `advise*.asm` (contracts, rules, intent, lint, fmt), `fix.asm` (proof-gated transactional `fix`), `serve.asm` (warm JSON-RPC 2.0 `serve` & `project` lens).

## Critical Invariants
- **Zero manual mirrors:** Never duplicate `struct State`, core structs, or OS-independent portable helpers across `sapphire.asm`, `sys.asm`, and `os_ruby.asm` — put shared layouts in `src/state.asm` and shared portable helpers in `src/sys_common.asm` (`tests/test_exe_seams.sh` gates `--emit exe` builds, contracts, and anti-mirror invariants on every `make check`).
- **No text-level CFG or register-state parsers in `advise_lint.asm`:** Keep `advise_lint.asm` text scanners strictly for lexical/naming/import/format checks. Any rule about register state, liveness, clobbers, or control flow must run over `ST_STMTS` + converged `advise.build_cfg` / `advise_contracts` with zero artificial caps.
- **Modularity:** Keep `.asm` units cohesive (~8–10K soft ceiling); split growing subsystems along clean boundaries via `include once` (like `core*.asm` and `advise*.asm`).
- In `ext.asm`, every portable op that clobbers registers or returns (`invoke`, `sys_trap`, native arms) must call `al_clear(ctx)` to preserve `aapcs64` alias-clobber tracking.
- Run `./sapphire check --target <abi> --failures-only --contracts src/sapphire.asm` **one target per invocation** (`sysv_x64`, `aapcs64`, `darwin_a64`); use `--only <sym> --json` for fast single-routine iteration (~15 ms on 4.5 MiB via raw-byte `do..end` skipping) and `-` for stdin snippets.
- Append new `struct State` fields at the **end** of `src/state.asm` (re-export `ST_*` in `src/sapphire.asm` & `src/os_ruby.asm`, and reset in `src/fix.asm` trial state); guard tail-`State` reads in `sys.asm`/`core*.asm`/`lexer.asm` against compact `difftest` stubs (`ST_OUT_BUF != 0` or `cur_file == "-"`).
- `ST_INTERN_TBL`, `ST_SYM_HT`, `ST_LOC_HT`, `ST_MOD_ALIAS_HT`, and `ST_CT_HT` are dynamically grown (zero caps), and `ST_LEX_SCRATCH` retains two idle `mmap_anon` buffers (source and tokens), released before layout or on compilation teardown. Moving arrays use `src/storage.asm`: keep indices across growth and never retain pointers into consumed regions.
- Grep `tests/difftest/` before renaming internal `src/` labels or adding cross-module calls, and keep `tests/difftest/wp_contracts.json` + frozen reference stubs in lockstep.

## Verification
- **Self-host fixed point:** `make` and `bash tests/test_selfhost.sh`.
- **Byte-identity regression sweep:** `make identity OLD=/path/to/baseline`.
- **ISA oracles** (required after encoder/disassembler edits; requires `llvm-mc` / cross-binutils; promote `./sapphire` first because `x86_gp.py` hardcodes `./sapphire`):
  - Fast sweep: `make test-isa`
  - Exhaustive: `bash tests/test_isa_x86_gp.sh --full`, `bash tests/test_isa_x86_simd.sh --full`, `bash tests/test_isa_a64_base.sh --full`, `bash tests/test_isa_a64_fpsimd.sh --full`.
