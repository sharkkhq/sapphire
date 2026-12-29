# Sapphire — Agent Guide

**Abstract notation, never machine behavior.** Every emitted byte, register write, stack frame, and CPU/GPU instruction is explicit, deterministic, and statically verifiable.

## Prime Directive: Self-Hardening Verification
Treat every defect found during review, auditing, debugging, or adversarial review as research into the verification infrastructure — not a one-off patch. For every finding, answer:
1. **Sapphire (`check`/`fix`)**: Could static checks (contracts, alias-clobber, bounds/layout, ABI, pin-safety, lint) have rejected this?
2. **VAPOR**: Could fuzzing, differential, or property/shadow checking have exposed this?
3. **Defogger**: Could binary provenance, KTR time-travel traces, Kscript assertions, or shader/memory checks have detected this?

When a defect class is generalizable, close the tooling gap (or file a focused follow-up) alongside the fix.

## Style & Naming
- **Plain English, prefix-free exports:** `import "path" as mod` namespaces symbols (`map.get`, `sha256.init`, never `map.hm_get`).
- **No C-isms or POSIX/GNU cruft:** Avoid `sz`/`cnt`/`ctx`/`buf`/`del`/`cap`/`_t`/`NULL` and `wcwidth`/`pread64`/`getopt`/`strcasecmp`. Use `u8..u64`, `i8..i64`, `f32`/`f64`, `usize`/`isize`, `ptr`/`c_long`/`c_ulong`, PascalCase structs, `0`/`1`, `_` private prefix, `(ptr, len)` slices, and caller-owned storage.
- **Formatting:** Single literal tab (`\t`) per block in `.asm` and `.hydro`; no ASCII-art alignment. Format with `./sapphire fmt --write <file.asm>`.

## High-Leverage Pitfalls
- **Reserved keywords & register names:** Never use directives/keywords (`reserve`, `fill`, `emit`, `str`, `f32`, `f64`, `push`, `pop`, `frame`, `pin`, `match`, `when`, `goto`, `continue`, `break`, `stack`) or **any x86/AArch64 register** (`fs`, `ds`, `cs`, `es`, `gs`, `ss`, `b0..b31`, `s0..s31`, `d0..d31`, `q0..q31`, `x11`, `ch`, `al`, `sp`, `lr`, `v0`) as labels, `let`s, or module aliases (`./sapphire inspect ident <name>`).
- **ABI overlaps & limits:** On `aapcs64`, `abi.arg0`/`ret0` share `x0` and `arg1`/`ret1` share `x1` — save or `assert_distinct` before writing `ret0`. On `sysv_x64`, `ret1`/`arg2` share `rdx`. On `win64_x64`, only `abi.arg0..arg3` exist.
- **Pin-safety & 0-byte import:** Reusable libraries must emit **0 bytes on import** (`region` + caller `emit`) and never clobber `abi.s5`, `r15` (x64), `x28` (AArch64), or `x18` (`darwin_a64`/`win64_a64`).
- **Hydro sources:** Import canonical `.hydro` directly; never generate or track `.asm` companions (`make check-hydro-sources`).
- **Graphics:** `std/draw2d/` is deprecated and migrating to `std/bifrost/` (`docs/draw2d-to-bifrost-migration.md`); use Bifrost for all new rendering.

## Ergonomics & Reuse
- **Portable `do ... end` by default** across all 6 ABIs (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`): use `abi.*`, `:=`, `sext*`/`zext*`, `addr.near`, `addr_stack`, `invoke`/`tail_invoke`/`invoke_ind`, `sys_trap`, `frame save ... locals(...) align 16`, `match`/`when` (0..4095), `struct Name, layout=c` + `assert`, `enum`, `alias`, `dll_import`, and `std/host_exe.asm`. Root files default to 64-bit; rely on `std/` auto-resolution and `sapphire.toml` (no `-I .` or `../../`).
- **Reuse `std/` first:** Query `./sapphire inspect api --search <sym>` (or `--filter <q>`, `<mod.asm> --json`) before reading full files. Prefer cross-OS `std/os/*.asm` facades, `std/crypto/random.asm`, and portable `shader compute|vertex|fragment` with `import "std/gpu/backend.asm" as gpu`.

## Core Commands
```bash
make                              # Stage-0 -> Stage-1 == Stage-2 fixed-point bootstrap (zero C compiler)
make update-bootstrap             # Cross-build, verify & promote bootstrap/sapphire-{sysv_x64,aapcs64,darwin_a64}
make check                        # Fast parallel gate; make check-full for full pre-push gate
make check-hydro-sources          # Reject tracked generated .asm companions and build-dir imports
make test-selfhost                # Also: test-std, test-gpu, test-gfx, test-hydro, test-defogger
./sapphire <build|run|check|fix|fmt|prove|test|inspect|new|exe|serve|version>  # see ./sapphire --help
./sapphire std-manifest --write   # Refresh std/manifest.{toml,kidx} and std/api.kidx after std/ edits
./hydro <compile|build|check|api|lex|parse>                                    # see ./hydro --help
./defogger <info|disas|context|decomp|cfg|xrefs|diff|note|sig|trace|patch|doctor|eval|type|pm4|perfetto|remote|tui|hardware|live|serve --mcp>
```

## Subtree Guides (Read Before Editing)
- `src/**`, `bootstrap/**` → `src/AGENTS.md`
- `std/**` → `std/AGENTS.md`
- `std/bifrost/**` → `std/bifrost/AGENTS.md` (+ `std/bifrost/drivers/AGENTS.md` for native backends)
- `tools/hydro/**`, `*.hydro` → `tools/hydro/AGENTS.md`
- `tools/defogger/**`, `tools/gpu-specgen/**` → `tools/defogger/AGENTS.md`
