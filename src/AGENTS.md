# `src/` — Self-Hosted Sapphire Compiler

Inherits root `AGENTS.md`. Local rules for `src/` and `bootstrap/`.

## Parallel Build & Bootstrap Safety
- Never overwrite `./sapphire` while concurrent builds/tests may run. Stage in an isolated temp dir and verify byte-identity before promoting:
  `tmp=$(mktemp -d) && ./bootstrap/sapphire build -t ${HOST_ABI:-sysv_x64} src/sapphire.asm -o "$tmp/s1" && chmod +x "$tmp/s1" && "$tmp/s1" build -t ${HOST_ABI:-sysv_x64} src/sapphire.asm -o "$tmp/s2" && cmp "$tmp/s1" "$tmp/s2"`
  (`darwin_a64`: copy `s1` to `s1.run` and `codesign -s - -f -i sapphire "$tmp/s1.run"` before running so unsigned `s1 == s2` holds).
- **Golden Stage-0 (`bootstrap/`):** Verified SHA-256 `sapphire-{sysv_x64,aapcs64,darwin_a64}` + `SHA256SUMS` (zero C compiler). New syntax adopted in `src/` requires 2-step promotion: implement & test with current golden → `make update-bootstrap` → adopt in `src/`. Pure internal refactors need no golden bump.

## Subsystem Map
- **Driver/OS/CLI:** `state.asm` (0-byte single source of truth for `State`/`ST_*`/structs), `sys_common.asm` (shared portable runtime), `sapphire.asm`, `sapphire_exe.asm`, `spine.asm`, `cli.asm`, `api.asm`, `query.asm`, `scaffold.asm`, `serve.asm`, `test_runner.asm`, `sys.asm` (Linux/Darwin primitives only), `os_ruby.asm` (Ruby capability primitives only), `toml.asm`.
- **Frontend/ABI:** `lexer.asm`, `expr.asm`, `ieee.hydro`, `core*.asm`, `ext.asm`, `frames.asm`.
- **ISA/Shaders/Outputs:** `x86_*.asm`, `a64_*.asm` (prefer table-driven `lookup_tbl*`/`rev_lookup_tbl`), `shader.asm`, `elf64_obj.asm`, `exe*.asm`, `macho_sign.asm`, `debug_info.asm`.
- **Advisor/Prover/Repair:** `advise*.asm`, `fix.asm`, `serve.asm`.

## Local Invariants
- **Zero manual mirrors:** Never duplicate `struct State` or OS-independent helpers across `sapphire.asm`, `sys.asm`, and `os_ruby.asm`; put shared layouts in `state.asm` and portable helpers in `sys_common.asm` (gated by `tests/test_exe_seams.sh`).
- **No text-level CFG/reg-state parsers in `advise_lint.asm`:** Lexical/naming/import/format checks only; register/liveness/clobber/CFG rules must run on `ST_STMTS` + `advise.build_cfg`/`advise_contracts` with zero caps.
- **Modularity:** ~8–10K soft ceiling per `.asm` unit; split via `include once`.
- **`ext.asm`:** Every register-clobbering or returning portable op (`invoke`, `sys_trap`, native arms) must call `al_clear(ctx)` for `aapcs64` alias-clobber tracking.
- **Self-checks:** Run `./sapphire check -t <abi> --failures-only --contracts src/sapphire.asm` **one target per invocation** (`sysv_x64`, `aapcs64`, `darwin_a64`); use `--only <sym> --json` for fast iteration and `-` for stdin.
- **`State` evolution:** Append new fields at the end of `src/state.asm` (add shared `ST_*` aliases in `src/state_aliases.asm` instead of duplicating across platform files; reset in `fix.asm` trial state); guard tail reads in `sys.asm`/`core*.asm`/`lexer.asm` against compact `difftest` stubs (`ST_OUT_BUF != 0` or `cur_file == "-"`).
- **Dynamic tables & storage:** `ST_INTERN_TBL`, `ST_SYM_HT`, `ST_LOC_HT`, `ST_MOD_ALIAS_HT`, `ST_CT_HT` grow dynamically (zero caps); `ST_LEX_SCRATCH` retains two idle `mmap_anon` buffers released before layout/teardown. Keep indices (not pointers) across `src/storage.asm` moving-array growth.
- **Difftest lockstep:** Grep `tests/difftest/` before renaming `src/` labels; keep `tests/difftest/wp_contracts.json` and frozen stubs in sync.

## Verification
- Self-host & identity: `make`, `bash tests/test_selfhost.sh`, `make identity OLD=<baseline>`.
- ISA oracles (required after codec edits; promote `./sapphire` first; needs `llvm-mc`/cross-binutils): `make test-isa` (fast), or `for s in tests/test_isa_{x86_gp,x86_simd,a64_base,a64_fpsimd}.sh; do bash "$s" --full || exit 1; done`.
